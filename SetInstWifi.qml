// Nyxus Suxyn — SetInstWifi: the WI-FI section (redesign build phase, 2026-11-28).
// It was the Network page's hero: a jumbo "99%", a pip bar and three read-outs in a bracketed
// card. The approved Network page opens on a WI-FI section instead (StSettingsNetwork): the radio
// switch, then the network you are on as a row with a "Connected" chip. Same probes, same figures.
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

SetCard {
    id: inst

    readonly property bool linked: Sys.wifiOn && Sys.wifiName !== ""
    // nl80211 link quality is 0..70
    readonly property real qual: Sys.netWifiQual >= 0 ? Math.min(70, Sys.netWifiQual) / 70 : (linked ? 0.6 : 0)
    property int wifiRate: 0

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

    // the page raises its own in-flight mark and flips the radio
    signal radioToggle()
    property bool radioPending: false
    property bool radioFailed: false

    heading: qsTr("Wi-Fi")
    summary: !Sys.hasWifi ? "" : (!Sys.wifiOn ? qsTr("Off") : (inst.linked ? qsTr("Connected") : qsTr("Not connected")))
    summaryTone: inst.linked ? "ok" : (Sys.wifiOn ? "warn" : "dim")

    // the radio (approved StSettingsNetwork, first row). No adapter, no switch: the row says so.
    SetRow {
        disc: "network-wireless"
        title: qsTr("Wi-Fi")
        sub: Sys.hasWifi ? qsTr("Turn the wireless radio on or off") : qsTr("This machine has no wireless adapter")
        SetSwitch {
            visible: Sys.hasWifi
            checked: Sys.wifiOn
            pending: inst.radioPending
            failed: inst.radioFailed
            onToggled: inst.radioToggle()
        }
    }
    // The network you are on. ONLY Wi-Fi figures belong here. The hero this replaces read
    // Sys.netIface / Sys.netLinkMbps / Sys.netText, which describe the ACTIVE route: with a cable
    // plugged in it showed the Ethernet link's 2500 Mb/s and "enp47s0" under the Wi-Fi name.
    readonly property var current: {
        var n = Sys.wifiNetworks || [];
        for (var i = 0; i < n.length; i++)
            if (n[i] && n[i].connected) return n[i];
        return null;
    }
    readonly property string signalWord: inst.qual >= 0.75 ? qsTr("strong signal") : inst.qual >= 0.5 ? qsTr("good signal")
                                       : inst.qual >= 0.25 ? qsTr("fair signal") : qsTr("weak signal")
    SetRow {
        visible: Sys.hasWifi && Sys.wifiOn
        disc: inst.linked && !(inst.current && Sys.wifiIsOpen(inst.current)) ? "network-wireless-encrypted" : "network-wireless"
        title: inst.linked ? Sys.wifiName : qsTr("Not connected")
        sub: {
            if (!inst.linked) return qsTr("Choose a network below");
            var out = [];
            if (inst.current) out.push(Sys.wifiIsOpen(inst.current) ? qsTr("Open") : qsTr("Secured"));
            out.push(inst.signalWord);
            if (inst.wifiRate > 0) out.push(qsTr("%1 Mb/s").arg(inst.wifiRate));
            return out.join(" · ");
        }
        chip: inst.linked ? qsTr("Connected") : ""
        chipTone: "ok"
        implicitHeight: 64
    }
}
