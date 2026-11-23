import QtQuick
import QtQuick.Layouts

// SetInstWifi — Wi-Fi's opening instrument: connection state, signal as pips,
// link speed and the network name.
SetInstrument {
    id: inst
    readonly property bool linked: Sys.wifiOn && Sys.wifiName !== ""
    readonly property real qual: Sys.netWifiQual >= 0 ? Math.min(70, Sys.netWifiQual) / 70 : (linked ? 0.6 : 0)
    label: qsTr("Connection")
    status: !Sys.wifiOn ? qsTr("Wi-Fi off") : (linked ? qsTr("Connected") : qsTr("Not connected"))
    level: !Sys.wifiOn ? -1 : (linked ? 0 : 1)
    live: Sys.netIface

    RowLayout {
        Layout.fillWidth: true
        spacing: Theme.s6
        Text {
            text: inst.linked ? Math.round(inst.qual * 100) + "%" : "—"
            font.family: FaceKit.fTech; font.pixelSize: 42; font.weight: Font.Black
            color: inst.linked ? FaceKit.text : FaceKit.dim
            Layout.preferredWidth: 130
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: Theme.s3
            SetPips { Layout.fillWidth: true; pipH: 12; frac: inst.linked ? inst.qual : 0; hot: inst.linked && inst.qual < 0.25 }
            Text {
                text: qsTr("SIGNAL")
                font.family: FaceKit.fNum; font.pixelSize: Theme.tMicro; font.letterSpacing: 1.6; color: FaceKit.dim
            }
        }
    }
    RowLayout {
        spacing: Theme.s8
        SetReadout { label: qsTr("Network"); value: inst.linked ? Sys.wifiName : qsTr("None") }
        SetReadout { label: qsTr("Link"); value: Sys.netLinkMbps > 0 ? String(Sys.netLinkMbps) : "—"; unit: Sys.netLinkMbps > 0 ? "Mb/s" : "" }
        SetReadout { label: qsTr("Throughput"); value: Sys.netText }
    }
}
