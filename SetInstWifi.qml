import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// SetInstWifi — Wi-Fi's opening instrument: connection state, signal as pips,
// link speed and the network name.
SetInstrument {
    id: inst
    readonly property bool linked: Sys.wifiOn && Sys.wifiName !== ""
    readonly property real qual: Sys.netWifiQual >= 0 ? Math.min(70, Sys.netWifiQual) / 70 : (linked ? 0.6 : 0)
    // Wi-Fi has no sysfs `speed`: ask NetworkManager for the in-use AP's bit rate
    // (no rescan; every 5 s while this instrument exists). Wired links keep Sys.netLinkMbps.
    property int wifiRate: 0
    readonly property int linkMbps: Sys.netLinkMbps > 0 ? Sys.netLinkMbps : inst.wifiRate
    Process {
        id: rateProc
        running: false
        command: ["nmcli", "-t", "-f", "IN-USE,RATE", "device", "wifi", "list", "--rescan", "no"]
        stdout: StdioCollector {
            onStreamFinished: {
                var best = 0;
                var lines = String(this.text || "").split("\n");
                for (var i = 0; i < lines.length; i++) {
                    var m = /^\*:(\d+)/.exec(lines[i]);
                    if (m) best = parseInt(m[1], 10);
                }
                inst.wifiRate = best;
            }
        }
    }
    Timer {
        interval: 5000; repeat: true; triggeredOnStart: true
        running: inst.linked
        onTriggered: { if (!rateProc.running) rateProc.running = true; }
    }
    onLinkedChanged: if (!inst.linked) inst.wifiRate = 0

    label: qsTr("Connection")
    status: !Sys.wifiOn ? qsTr("Wi-Fi off") : (linked ? qsTr("Connected") : qsTr("Not connected"))
    level: !Sys.wifiOn ? -1 : (linked ? 0 : 1)
    live: Sys.netIface

    RowLayout {
        Layout.fillWidth: true
        spacing: Theme.s6
        SetNum {
            text: inst.linked ? Math.round(inst.qual * 100) + "%" : "—"
            size: Theme.instTNum
            color: inst.linked ? FaceKit.text : FaceKit.dim
            Layout.preferredWidth: 130
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: Theme.s3
            SetPips { Layout.fillWidth: true; pipH: 12; frac: inst.linked ? inst.qual : 0; hot: inst.linked && inst.qual < 0.25 }
            Text {
                renderType: Theme.textCrisp
                text: qsTr("SIGNAL")
                font.family: FaceKit.fNum; font.pixelSize: Theme.tMicro; font.letterSpacing: 1.6; color: FaceKit.dim
            }
        }
    }
    RowLayout {
        spacing: Theme.s8
        SetReadout { label: qsTr("Network"); value: inst.linked ? Sys.wifiName : qsTr("None") }
        SetReadout { label: qsTr("Link"); value: inst.linkMbps > 0 ? String(inst.linkMbps) : "—"; unit: inst.linkMbps > 0 ? "Mb/s" : "" }
        SetReadout { label: qsTr("Throughput"); value: Sys.netText }
    }
}
