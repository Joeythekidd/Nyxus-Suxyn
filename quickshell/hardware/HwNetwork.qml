import ".."
import "../appkit"
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// ── NETWORK ────────────────────────────────────────────────
ColumnLayout {
    id: hw
    required property var win
    anchors.fill: parent
    visible: win.view === "Network"
    spacing: Theme.s4
    RowLayout {
        Layout.fillWidth: true
        spacing: Theme.s3
        Text {
            renderType: Theme.textCrisp
            text: qsTr("Network")
            color: Theme.swaText
            font.family: Theme.fUiTitle
            font.pixelSize: Theme.tDisplay
            font.weight: Font.DemiBold
            elide: Text.ElideRight
            clip: true
        }
        Item { Layout.fillWidth: true }
    }
    Flickable {
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        contentWidth: width
        contentHeight: netCol.implicitHeight
        boundsBehavior: Flickable.StopAtBounds
        ColumnLayout {
            id: netCol
            width: parent.width
            spacing: Theme.s4
            Repeater {
                model: win.net || []
                HwPanel {
                    id: netPanel
                    required property var modelData
                    Layout.fillWidth: true
                    implicitHeight: netBody.implicitHeight + 2 * Theme.s5 + Theme.s6
                    kicker: win.n(netPanel.modelData.name) + " · " + win.netKindLabel(netPanel.modelData.kind)
                    trailing: win.hasValue(netPanel.modelData.state) ? String(netPanel.modelData.state).toUpperCase() : qsTr("STATE NOT REPORTED")
                    pipKind: netPanel.modelData.state === "up" ? "ice" : "off"
                    live: (Number(netPanel.modelData.rx_rate) + Number(netPanel.modelData.tx_rate)) > 200000
                    ColumnLayout {
                        id: netBody
                        Layout.fillWidth: true
                        spacing: Theme.s2
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Theme.s6
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: Theme.s2
                                HwStatLine { win: hw.win;
                                    label: qsTr("Link speed")
                                    value: win.linkSpeed(netPanel.modelData.speed_mbps)
                                }
                                HwStatLine { win: hw.win; label: qsTr("MAC"); value: netPanel.modelData.mac ? netPanel.modelData.mac : "—" }
                                HwStatLine { win: hw.win; label: qsTr("MTU"); value: win.n(netPanel.modelData.mtu) }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: Theme.s2
                                HwStatLine { win: hw.win; label: qsTr("Down"); value: win.rate(netPanel.modelData.rx_rate, netPanel.modelData.rate_reason) }
                                HwStatLine { win: hw.win; label: qsTr("Up"); value: win.rate(netPanel.modelData.tx_rate, netPanel.modelData.rate_reason) }
                                HwStatLine { win: hw.win;
                                    label: qsTr("Addresses")
                                    value: (netPanel.modelData.addrs && netPanel.modelData.addrs.length) ? netPanel.modelData.addrs.join("  ") : qsTr("none")
                                }
                            }
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: Theme.s2
                            visible: !!(netPanel.modelData.wifi && netPanel.modelData.wifi.connected)
                            HwMeterRow { win: hw.win;
                                labelW: 80
                                valueW: 128
                                label: qsTr("Signal")
                                value: win.wifiSignalText(netPanel.modelData.wifi)
                                fill: netPanel.modelData.wifi ? win.signalFill(netPanel.modelData.wifi.signal_dbm) : 0
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: Theme.s6
                                HwStatLine { win: hw.win; label: qsTr("SSID"); value: netPanel.modelData.wifi ? win.n(netPanel.modelData.wifi.ssid) : "—" }
                                HwStatLine { win: hw.win; label: qsTr("Band"); value: netPanel.modelData.wifi ? win.wifiBand(netPanel.modelData.wifi.freq_mhz) : "—" }
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: Theme.s6
                                HwStatLine { win: hw.win; label: qsTr("Rx rate"); value: win.wifiLinkText(netPanel.modelData.wifi, "rx_mbit") }
                                HwStatLine { win: hw.win; label: qsTr("Tx rate"); value: win.wifiLinkText(netPanel.modelData.wifi, "tx_mbit") }
                            }
                        }
                    }
                }
            }
        }
    }
}
