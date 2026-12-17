// Nyxus Suxyn — SetInstWifi: the WI-FI section (redesign build phase, 2026-11-28).
// It was the Network page's hero: a jumbo "99%", a pip bar and three read-outs in a bracketed
// card. The approved Network page opens on a WI-FI section instead (StSettingsNetwork): the radio
// switch, then the network you are on as a row with a "Connected" chip. Same probes, same figures.
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

SetCard {
    id: inst

    readonly property bool linked: Sys.wifiOn && Sys.wifiConnected
    // nl80211 link quality is 0..70. Without it (no reading yet), the joined network's own scan
    // signal, from the same list the page's OTHER NETWORKS rows read (Sys.wifiNetworks), so the
    // joined row and the list never disagree about the same network; 0.6 only when neither is known.
    readonly property real qual: Sys.netWifiQual >= 0 ? Math.min(70, Sys.netWifiQual) / 70
                               : (inst.current ? Sys.wifiPct(inst.current) / 100 : (linked ? 0.6 : 0))
    // the page says when the joined network carries no route to the internet (its CONNECTION
    // DETAILS read no default route): this row then says so too, so the page tells one story
    property bool noInternet: false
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
    onLinkedChanged: if (!inst.linked) { inst.wifiRate = 0; inst.open = false; }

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
    // the house signal glyphs wifi-1..4, on the same four steps as the words
    readonly property int signalLevel: inst.qual >= 0.75 ? 4 : inst.qual >= 0.5 ? 3 : inst.qual >= 0.25 ? 2 : 1

    // ONE Wi-Fi network's disc, for this row and every row of the page's OTHER NETWORKS (approved
    // StSettingsNetwork: a Wi-Fi glyph per network, a lock on the secured ones). The glyph is the
    // house signal drawing for the network's strength (wifi-1..4, the unreached arcs faint), so a
    // weak network no longer wears full bars; a secured network adds the house lock (NyxIcons
    // "lock", ring-less small tier) on the disc's open lower-right, in the status colour of the
    // approved secured disc (network-wireless-encrypted draws its lock in @OK@). Both drawings are
    // the house set's own; nothing new is drawn.
    component WifiDisc: Item {
        id: wd
        property int level: 4
        property bool secured: false
        implicitWidth: 32; implicitHeight: 32
        width: 32; height: 32
        Loader { active: !Theme.mxBleed; visible: active; anchors.fill: parent
            sourceComponent: SetDisc { disc: "wifi-" + Math.max(1, Math.min(4, wd.level)); size: 32 } }
        // settings-hub-1211: the gold-rimmed disc becomes a black one with the same four steps in white
        MbPool { visible: Theme.mxBleed; anchors.fill: parent; kind: "chip"; radius: 16; wear: false }
        Loader { active: Theme.mxBleed; x: 6; y: 3; width: 20; height: 24; 
            // the house's own wifi mark, lit from the foot up as far as the signal reaches. A mark, not a drawing: the rows
            // are rebuilt on every scan and a Canvas starts empty each time
            sourceComponent: Item {
                SetGlyph { id: far; mx: Theme.mx; name: "wifi"; size: 18; color: Theme.mbA(0.26); x: 1; y: 3 }
                Item { x: 1; width: 18; height: Math.round(18 * [0.34, 0.52, 0.7, 1][Math.max(1, Math.min(4, wd.level)) - 1]); y: 3 + 18 - height; clip: true
                    SetGlyph { mx: Theme.mx; name: "wifi"; size: 18; color: Theme.mbW; y: parent.height - 18 } }
            } }
        // 10 px at (20, 19): clear of the inner arc's end, on the ring like the approved VPN disc's lock
        SetGlyph { mx: Theme.mx; visible: wd.secured; name: "lock"; size: 10; color: Theme.mxBleed ? Theme.mbT2 : Theme.okMi; x: 20; y: 19 }
    }
    SetRow {
        visible: Sys.hasWifi && Sys.wifiOn
        // joined: the network's own disc (its strength, and the lock when secured), as every network
        // row of the page; not joined: the full Wi-Fi drawing with no lock
        lead: WifiDisc { level: inst.linked ? inst.signalLevel : 4
                         secured: inst.linked && !(inst.current && Sys.wifiIsOpen(inst.current)) }
        title: inst.linked ? Sys.wifiName : qsTr("Not connected")
        sub: {
            if (!inst.linked) return qsTr("Choose a network below");
            var out = [];
            if (inst.current) out.push(Sys.wifiIsOpen(inst.current) ? qsTr("Open") : qsTr("Secured"));
            out.push(inst.signalWord);
            if (inst.wifiRate > 0) out.push(qsTr("%1 Mb/s").arg(inst.wifiRate));
            if (NetWatch.portal) out.push(qsTr("sign-in needed"));
            else if (inst.noInternet) out.push(qsTr("no internet"));
            return out.join(" · ");
        }
        chip: inst.linked ? (NetWatch.portal ? qsTr("Sign in") : qsTr("Connected")) : ""
        chipTone: NetWatch.portal ? "warn" : "ok"
        implicitHeight: 64
        // a tap opens the joined network's own rows (Disconnect, Forget). They were on its second row
        // under KNOWN NETWORKS; each network is now listed once.
        navigates: inst.linked
        chevron: false
        onActivated: inst.open = !inst.open
    }
    property bool open: false
    SetRow {
        visible: inst.open && inst.linked
        icon: "x"
        title: qsTr("Disconnect")
        sub: qsTr("Leaves %1 · Wi-Fi stays on").arg(Sys.wifiName)
        // cutting the live link interrupts what is using it: danger, asked twice (as Bluetooth's Disconnect)
        SetButton {
            text: qsTr("Disconnect")
            danger: true
            confirmText: qsTr("Disconnect %1").arg(Sys.wifiName)
            busy: Sys.wifiBusy && Sys.wifiBusyName === String(Sys.wifiName)
            onClicked: { inst.open = false; Sys.wifiDisconnect(String(Sys.wifiName)); }
        }
    }
    SetRow {
        visible: inst.open && inst.linked
        icon: "trash"
        title: qsTr("Forget %1").arg(Sys.wifiName)
        sub: qsTr("Disconnects and removes its saved password")
        SetButton {
            text: qsTr("Forget")
            danger: true
            confirmText: qsTr("Forget %1").arg(Sys.wifiName)
            busy: Sys.wifiBusy && Sys.wifiBusyKind === "forget"
            onClicked: { inst.open = false; Sys.wifiForget(String(Sys.wifiName)); }
        }
    }
}
