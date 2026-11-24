pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ Devices ▸ Wi-Fi.
//
// Quickshell.Networking for the radio and the scan list (same graph as the
// flyout). nmcli only for a NEW network's password, rescan, forget, and
// the IPv4 line. GUI fields, not a terminal. No NetworkManager secret
// agent (TRK-3114) — unknown SSIDs join from this page.
import Quickshell
import Quickshell.Io
import Quickshell.Networking
import QtQuick
import QtQuick.Layouts

SetPage {
    id: page
    property var entry: null
    // TRK-3435: shipped-first PATH via `env`, never a shell. Ruling:
    // SetPageBackup.qml.
    readonly property string execPath: "PATH="
        + (Quickshell.env("NYXUS_BIN_DIR") || "/usr/local/bin")
        + ":" + Quickshell.env("PATH")

    title: qsTr("Wi-Fi")
    blurb: qsTr("Scan, join, and forget wireless networks. Ethernet is a fact on this page too.")

    property string joinName: ""
    property string joinPass: ""
    property string forgetName: ""
    property string lastNote: ""
    property string ipv4: ""
    property bool portal: false
    property string portalNote: ""

    readonly property var wifiDevs: {
        var out = [];
        var devs = Networking.devices ? Networking.devices.values : [];
        for (var i = 0; i < devs.length; ++i)
            if (devs[i] && devs[i].type === DeviceType.Wifi)
                out.push(devs[i]);
        return out;
    }

    readonly property var wiredDevs: {
        var out = [];
        var devs = Networking.devices ? Networking.devices.values : [];
        for (var i = 0; i < devs.length; ++i)
            if (devs[i] && devs[i].type !== DeviceType.Wifi)
                out.push(devs[i]);
        return out;
    }

    readonly property var nets: {
        var out = [];
        for (var i = 0; i < page.wifiDevs.length; ++i) {
            var list = page.wifiDevs[i].networks
                       ? page.wifiDevs[i].networks.values : [];
            for (var j = 0; j < list.length; ++j)
                if (list[j] && list[j].name)
                    out.push(list[j]);
        }
        // TRK-3729 · MERGE, DO NOT CHOOSE. The first attempt fell back to the
        // nmcli scan only when the module returned NOTHING, and that was wrong
        // in a way only the owner's screen showed: the module returns exactly
        // ONE network — the one already connected — so `length === 0` was never
        // true, the fallback never fired, and the page still said "everything
        // in range is already saved" with four unsaved networks in range.
        //
        //     NETPROBE after-3s devices: 3  aps: 1
        //     late dev[2] name=wlo1 type=1 isWifiEnum=true netCount=1
        //
        // So the module is authoritative for what it DOES report (it carries
        // the live connected state), and nmcli supplies everything it does not.
        // Keyed by SSID, module entry wins on collision.
        var have = ({});
        for (var k = 0; k < out.length; ++k)
            if (out[k] && out[k].name)
                have[out[k].name] = true;
        for (var m = 0; m < page.cliNets.length; ++m)
            if (!have[page.cliNets[m].name])
                out.push(page.cliNets[m]);
        out.sort(function (a, b) {
            if (a.connected !== b.connected)
                return a.connected ? -1 : 1;
            if (!!a.known !== !!b.known)
                return a.known ? -1 : 1;
            return (b.signalStrength || 0) - (a.signalStrength || 0);
        });
        return out;
    }

    readonly property var knownNets: page.nets.filter(function (n) {
        return n.connected || n.known;
    })
    readonly property var freshNets: page.nets.filter(function (n) {
        return !n.connected && !n.known;
    })

    function wiredLabel(d) {
        if (!d)
            return qsTr("Wired");
        if (d.connected)
            return qsTr("Connected");
        return qsTr("Unplugged");
    }

    // ── TRK-3729 · THE SCAN LIST COMES FROM nmcli, BECAUSE THE MODULE'S IS
    //    EMPTY ────────────────────────────────────────────────────────────
    //
    // Owner: "i need to be able to see networks to connect to my wifi", and
    // separately "it dont even bring up wifi networks or anything" — on BOTH
    // machines. Not a driver problem and not a radio problem: `nmcli device
    // wifi list` on the same machine returns three access points while the
    // picker shows none.
    //
    // MEASURED, docs/proof/audit-0901/netprobe/:
    //
    //     NETPROBE after-3s devices: 3  aps: 0
    //     late dev[1] name=wlo1 type=1 isWifiEnum=true hasNetworks=true netCount=0
    //
    // So Quickshell.Networking finds the adapter, types it correctly as Wifi,
    // and hands back an EMPTY networks list — before and after an explicit
    // `nmcli device wifi rescan`. The device graph works; the access-point
    // half of it does not report on this build (Quickshell 0.3.0, Arch).
    //
    // The page therefore reads the list the same way it already joins, forgets
    // and rescans: through nmcli. That is not a new dependency being smuggled
    // in — the header note above says "nmcli only for a NEW network's password,
    // rescan, forget, and the IPv4 line", and this adds the list to that set
    // for as long as the module cannot supply it.
    //
    // The module is still preferred when it has anything, so this evaporates
    // on its own if a later Quickshell starts reporting: see `nets`.
    //
    // TERSE OUTPUT ESCAPES COLONS AS "\:" AND SSIDs MAY CONTAIN THEM, so the
    // split is done by hand rather than with String.split(":"), which would
    // quietly cut a network named "Foo:Bar" into two fields and mis-key every
    // column after it.
    function splitTerse(line) {
        var out = [];
        var cur = "";
        for (var i = 0; i < line.length; ++i) {
            var c = line.charAt(i);
            if (c === "\\" && i + 1 < line.length) { cur += line.charAt(++i); continue; }
            if (c === ":") { out.push(cur); cur = ""; continue; }
            cur += c;
        }
        out.push(cur);
        return out;
    }

    // SSIDs of every saved connection, so a scanned network can be shown as
    // known (join without a password) rather than offered as new.
    property var savedNames: []

    // What nmcli last reported. Shape matches what the list delegates read off
    // the module's objects: name / signalStrength / connected / known.
    property var cliNets: []

    Process {
        id: savedProc
        running: false
        command: ["sh", "-c", page.execPath
            + ' nmcli -t -f NAME,TYPE connection show 2>/dev/null']
        stdout: StdioCollector {
            onStreamFinished: {
                var names = [];
                var lines = String(this.text).split("\n");
                for (var i = 0; i < lines.length; ++i) {
                    if (!lines[i]) continue;
                    var f = page.splitTerse(lines[i]);
                    if (f.length >= 2 && f[1].indexOf("wireless") >= 0 && f[0])
                        names.push(f[0]);
                }
                page.savedNames = names;
                scanProc.running = true;
            }
        }
    }

    Process {
        id: scanProc
        running: false
        command: ["sh", "-c", page.execPath
            + ' nmcli -t -f IN-USE,SSID,SIGNAL,SECURITY device wifi list 2>/dev/null']
        stdout: StdioCollector {
            onStreamFinished: {
                var seen = ({});
                var out = [];
                var lines = String(this.text).split("\n");
                for (var i = 0; i < lines.length; ++i) {
                    if (!lines[i]) continue;
                    var f = page.splitTerse(lines[i]);
                    if (f.length < 3) continue;
                    var ssid = f[1];
                    // A hidden network reports an empty SSID. There is nothing
                    // to show and nothing to click, so it is dropped rather
                    // than rendered as a blank row.
                    if (!ssid) continue;
                    // The same SSID on 2.4 and 5 GHz arrives twice; keep the
                    // stronger. Without this the owner sees his own network
                    // listed two or three times, which is what a raw scan looks
                    // like and not what a picker should.
                    var sig = parseInt(f[2], 10) || 0;
                    if (seen[ssid] !== undefined) {
                        if (sig > out[seen[ssid]].signalStrength)
                            out[seen[ssid]].signalStrength = sig;
                        if (f[0] === "*")
                            out[seen[ssid]].connected = true;
                        continue;
                    }
                    seen[ssid] = out.length;
                    out.push({
                        name: ssid,
                        signalStrength: sig,
                        secure: (f.length > 3 && f[3] !== "" && f[3] !== "--"),
                        connected: f[0] === "*",
                        known: page.savedNames.indexOf(ssid) >= 0
                    });
                }
                page.cliNets = out;
            }
        }
    }

    // Refresh while the page is open. 10s is slow enough not to hammer
    // NetworkManager and quick enough that a network appearing feels live.
    Timer {
        interval: 10000
        running: page.visible
        repeat: true
        triggeredOnStart: true
        onTriggered: savedProc.running = true
    }

    Process {
        id: joiner
        running: false
        command: ["nmcli", "device", "wifi", "connect", page.joinName, "password", page.joinPass]
        onExited: function (code) {
            page.joinPass = "";
            page.lastNote = code === 0
                ? qsTr("Connected to %1").arg(page.joinName)
                : qsTr("Could not join — wrong password, or NetworkManager refused.");
            if (code === 0)
                page.joinName = "";
            ipProc.running = true;
        }
    }

    Process {
        id: forgetter
        running: false
        command: ["nmcli", "connection", "delete", "id", page.forgetName]
        onExited: function (code) {
            page.lastNote = code === 0
                ? qsTr("Forgot %1").arg(page.forgetName)
                : qsTr("Could not forget that network.");
            page.forgetName = "";
        }
    }

    Process {
        id: rescan
        running: false
        command: ["nmcli", "device", "wifi", "rescan"]
        onExited: function (code) {
            if (code !== 0)
                page.lastNote = qsTr("Rescan did not run (no Wi-Fi device, or nmcli refused).");
        }
    }

    Process {
        id: ipProc
        running: false
        command: ["sh", "-c",
            'nmcli -t -f IP4.ADDRESS,GENERAL.CONNECTION,GENERAL.TYPE device show 2>/dev/null '
          + '| awk -F: \'/^GENERAL.TYPE:wifi$/ {w=1} /^GENERAL.TYPE:/ && !/wifi/ {w=0} '
          + 'w && /^IP4.ADDRESS/ { gsub(/\\/.*$/, "", $2); print $2; exit }\'']
        stdout: StdioCollector {
            onStreamFinished: {
                page.ipv4 = String(this.text).trim();
            }
        }
    }

    Process {
        id: portalProbe
        running: false
        command: ["env", page.execPath, "nyxus-portal-watch", "--json"]   // TRK-3435
        stdout: StdioCollector {
            onStreamFinished: {
                var raw = String(this.text || "").trim();
                try {
                    var d = JSON.parse(raw);
                    page.portal = !!(d.portal || d.state === "PORTAL"
                                     || d.connectivity === "PORTAL");
                } catch (e) {
                    page.portal = false;
                }
            }
        }
    }

    Process {
        id: portalOpen
        running: false
        command: ["env", page.execPath, "nyxus-portal-watch", "--open"]   // TRK-3435
        onExited: function (code) {
            page.portalNote = code === 0
                              ? qsTr("Opened the sign-in page")
                              : qsTr("Could not open the sign-in page");
            portalProbe.running = true;
        }
    }

    Component.onCompleted: {
        ipProc.running = true;
        portalProbe.running = true;
    }

    SetCard {
        heading: qsTr("Sign in to this network")
        tone: page.tone
        visible: page.portal
        note: qsTr("Hotel and cafe Wi-Fi can look connected until you sign in on a page. This opens that page. It never opens a browser by itself.")

        SetIceFace {
            kicker: qsTr("PORTAL")
            reading: qsTr("NEEDED")
            caption: qsTr("This network is waiting for a sign-in")
            selected: true
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s4
            Layout.rightMargin: Theme.s4

            SetButton {
                text: qsTr("Sign in…")
                tone: page.tone
                busy: portalOpen.running
                enabled: !portalOpen.running
                onClicked: portalOpen.running = true
            }
        }

        SetIceFace {
            visible: page.portalNote !== ""
            compact: true
            kicker: qsTr("NOTE")
            caption: page.portalNote
        }
    }

    SetCard {
        heading: qsTr("This machine")
        tone: page.tone
        note: page.wiredDevs.length === 0 && !Sys.hasWifi
              ? qsTr("No network devices reported.")
              : qsTr("Wi-Fi is the same radio the flyout toggles.")

        Repeater {
            model: page.wiredDevs
            delegate: SetIceFace {
                required property var modelData
                compact: true
                kicker: qsTr("ETHERNET")
                reading: page.wiredLabel(modelData)
                caption: String(modelData.name || modelData.iface || qsTr("Wired"))
                selected: !!modelData.connected
            }
        }

        SetIceFace {
            visible: page.wiredDevs.length === 0
            compact: true
            kicker: qsTr("ETHERNET")
            caption: qsTr("No wired interface")
        }

        SetIceFace {
            kicker: qsTr("WI-FI")
            reading: !Sys.hasWifi ? qsTr("None") : (Sys.wifiOn ? qsTr("On") : qsTr("Off"))
            caption: !Sys.hasWifi
                     ? qsTr("No wireless adapter")
                     : (Sys.wifiOn
                        ? (page.ipv4 !== ""
                           ? qsTr("On this machine · %1").arg(page.ipv4)
                           : qsTr("Scanning and connecting"))
                        : qsTr("Radio off"))
            selected: Sys.hasWifi && Sys.wifiOn
            interactive: Sys.hasWifi
            onActivated: {
                if (Sys.hasWifi)
                    Sys.toggleWifi();
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s4
            Layout.rightMargin: Theme.s4
            visible: Sys.hasWifi && Sys.wifiOn

            SetButton {
                text: qsTr("Rescan")
                tone: page.tone
                busy: rescan.running
                enabled: !rescan.running
                onClicked: rescan.running = true
            }
        }
    }

    SetCard {
        heading: qsTr("Known networks")
        tone: page.tone
        visible: Sys.hasWifi && Sys.wifiOn
        note: qsTr("Tap a saved plate to connect or disconnect. Forget drops the remembered password.")

        SetIceFace {
            visible: page.knownNets.length === 0
            compact: true
            kicker: qsTr("SAVED")
            caption: qsTr("Nothing remembered yet")
            detail: qsTr("Join a network below and it will appear here.")
        }

        Repeater {
            model: page.knownNets
            delegate: ColumnLayout {
                id: kn
                required property var modelData
                Layout.fillWidth: true
                spacing: Theme.s2

                SetIceFace {
                    Layout.fillWidth: true
                    compact: true
                    // TRK-3428: connected = the FILLED GROUND, the build's
                    // own state language — the word alone did not read.
                    // TRK-3506: `selected` was bound TWICE on this object (here
                    // and again below `fillPct`). QML does not merge duplicate
                    // bindings, it rejects the whole object — which made the
                    // TYPE unavailable, so Settings > Wi-Fi loaded nothing at
                    // all and clicking it in the sidebar showed an empty page.
                    // The `!!` coercion from the duplicate is kept here, so the
                    // rendered state is unchanged; only the second binding goes.
                    selected: !!kn.modelData.connected
                    kicker: kn.modelData.connected ? qsTr("CONNECTED") : qsTr("SAVED")
                    reading: kn.modelData.signalStrength
                             ? (kn.modelData.signalStrength + "%") : ""
                    caption: String(kn.modelData.name)
                    detail: kn.modelData.connected
                            ? (page.ipv4 !== "" ? page.ipv4 : qsTr("On this machine now"))
                            : qsTr("Password remembered")
                    fillPct: kn.modelData.signalStrength
                             ? Number(kn.modelData.signalStrength) : -1
                    interactive: true
                    onActivated: {
                        if (kn.modelData.connected)
                            kn.modelData.disconnect();
                        else
                            kn.modelData.connect();
                        ipProc.running = true;
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    Layout.leftMargin: Theme.s4
                    Layout.rightMargin: Theme.s4
                    visible: !!kn.modelData.known || !!kn.modelData.connected

                    SetButton {
                        text: qsTr("Forget")
                        danger: true
                        confirmText: qsTr("Forget %1").arg(String(kn.modelData.name))
                        tone: page.tone
                        busy: forgetter.running && page.forgetName === String(kn.modelData.name)
                        onClicked: {
                            page.forgetName = String(kn.modelData.name);
                            forgetter.command = ["nmcli", "connection", "delete", "id", page.forgetName];
                            forgetter.running = true;
                        }
                    }
                }
            }
        }
    }

    SetCard {
        heading: qsTr("Available")
        tone: page.tone
        visible: Sys.hasWifi && Sys.wifiOn
        note: qsTr("A new network asks for the password here, and NetworkManager keeps it for next time.")

        Repeater {
            model: page.freshNets
            delegate: SetIceFace {
                required property var modelData
                compact: true
                kicker: qsTr("AVAILABLE")
                reading: modelData.signalStrength ? (modelData.signalStrength + "%") : ""
                caption: String(modelData.name)
                detail: qsTr("Needs password")
                fillPct: modelData.signalStrength ? Number(modelData.signalStrength) : -1
                interactive: true
                onActivated: page.joinName = String(modelData.name)
            }
        }

        SetIceFace {
            visible: page.freshNets.length === 0 && page.nets.length === 0
            compact: true
            kicker: qsTr("SCAN")
            caption: qsTr("Looking for networks…")
            attention: rescan.running
        }

        SetIceFace {
            visible: page.freshNets.length === 0 && page.nets.length > 0
            compact: true
            kicker: qsTr("IN RANGE")
            caption: qsTr("Everything in range is already saved, or the scan is quiet.")
        }
    }

    SetCard {
        heading: qsTr("Join a network")
        tone: page.tone
        visible: page.joinName !== ""
        note: qsTr("Password stays in this window. nmcli is the backend, not the UI.")

        SetIceFace {
            kicker: qsTr("JOIN")
            caption: page.joinName
            detail: qsTr("Network password")
        }

        TextInput {
            id: pw
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s4
            Layout.rightMargin: Theme.s4
            Layout.preferredHeight: 28
            echoMode: TextInput.Password
            color: Theme.text
            font.family: Theme.fUi
            font.pixelSize: Theme.tLabel
            text: page.joinPass
            onTextChanged: page.joinPass = text
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.leftMargin: Theme.s4
            Layout.rightMargin: Theme.s4
            spacing: Theme.s3

            SetButton {
                text: qsTr("Connect")
                tone: page.tone
                busy: joiner.running
                enabled: page.joinPass.length > 0 && !joiner.running
                onClicked: joiner.running = true
            }
            SetButton {
                text: qsTr("Cancel")
                tone: page.tone
                onClicked: { page.joinName = ""; page.joinPass = ""; }
            }
        }
    }

    SetCard {
        heading: qsTr("Also on this machine")
        tone: page.tone

        SetRow {
            title: qsTr("Firewall")
            sub: qsTr("Inbound policy — same switch as Security")
            navigates: true
            onActivated: Bus.openSettings("firewall")
        }
        SetRow {
            title: qsTr("Bluetooth")
            navigates: true
            onActivated: Bus.openSettings("bluetooth")
        }
        SetRow {
            title: qsTr("Sound")
            sub: qsTr("Default output — tap a stone, no terminal")
            navigates: true
            onActivated: Bus.openSettings("sound")
        }
        SetRow {
            title: qsTr("Display")
            sub: qsTr("Monitors and Night Light")
            navigates: true
            onActivated: Bus.openSettings("display")
        }
        SetRow {
            title: qsTr("USB & removable")
            sub: qsTr("Mount, eject, automount")
            navigates: true
            onActivated: Bus.openSettings("usb")
        }
        SetRow {
            title: qsTr("Printers & scanners")
            navigates: true
            onActivated: Bus.openSettings("printers")
        }

        SetIceFace {
            visible: page.lastNote !== ""
            compact: true
            kicker: qsTr("NOTE")
            caption: page.lastNote
        }
    }
}
