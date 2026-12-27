pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ Devices ▸ Wi-Fi.
//
// Quickshell.Networking for the radio and the scan list (same graph as the
// flyout). nmcli only for a NEW network's password, rescan, forget, and
// the IPv4 line. GUI fields, not a terminal. Unknown SSIDs join from this
// page; any password NetworkManager misses later is asked for by
// NmAgent.qml (its secret agent, audit F8).
// TRK-4300: airplane mode, VPN import/remove, connection details, IP/DNS/
// metered editing, Wi-Fi password, hotspot and Ethernet status — see the
// block comment above `hotspotName`.
import Quickshell
import Quickshell.Io
import Quickshell.Networking
import QtQuick
import "NetLogic.js" as L
import QtQuick.Layouts

SetPage {
    id: page
    property var entry: null
    // TRK-3435: shipped-first PATH via `env`, never a shell. Ruling:
    // SetPageBackup.qml.
    readonly property string execPath: "PATH="
        + (Quickshell.env("NYXUS_BIN_DIR") || "/usr/local/bin")
        + ":" + Quickshell.env("PATH")

    readonly property string netIo: String(Qt.resolvedUrl("net-io.py")).replace(/^file:\/\//, "")
    ownStage: true      // page-hero (T-0109): this page opens on its own posture stage (netPosture)
    title: qsTr("Wi-Fi")
    // Wi-Fi is joined to a network right now (it may or may not be the one carrying the traffic)
    readonly property bool wifiJoined: Sys.wifiOn && Sys.wifiConnected
    // This page IS the Network & internet page of the approved render (Wi-Fi, other networks,
    // wired, VPN, airplane mode on one page): Settings.qml heads it with the section's name
    // (`sectionPages`), with no third crumb.
    blurb: qsTr("Scan, join and forget Wi-Fi networks. Wired connections are shown here too.")

    property string joinName: ""
    property string joinPass: ""
    // a network that does not broadcast its name: the owner types it (GAP-02 #1)
    property bool joinHidden: false
    // WPA-Enterprise (802.1X) join state (P1-5a)
    property string joinSecurity: "psk"   // "psk" | "open" | "eap"
    property string eapMethod: "peap"     // "peap" | "ttls" | "tls"
    property string eapPhase2: "mschapv2" // PEAP: mschapv2|gtc|md5; TTLS: mschapv2|pap|gtc|chap
    property string eapIdentity: ""
    property string eapAnonIdentity: ""
    property string eapCaCert: ""
    property string eapDomainMatch: ""
    property bool eapNoVerifyCa: false    // explicit opt-out only; default verifies with system CA or chosen CA cert
    property string eapClientCert: ""
    property string eapPrivateKey: ""
    property string eapKeyPass: ""
    property string _eapPayload: ""       // JSON held only until eapJoin writes stdin, then wiped immediately
    property string pickTarget: ""        // "vpn-wg" | "vpn-ovpn" | "eap-ca" | "eap-client" | "eap-key"
    // the VPN row opens to its import rows
    property bool vpnOpen: false
    property string hiddenName: ""
    property string forgetName: ""
    property string lastNote: ""
    property string ipv4: ""
    property string linkSpeed: ""
    property string actSsid: ""
    // the captive-portal facts come from NetWatch (one watcher for the whole shell, not one per page)
    readonly property bool portal: NetWatch.portal
    readonly property string portalNote: NetWatch.portalNote
    readonly property string connectivityState: ({ portal: "sign-in required", full: "online", limited: "connected, no internet", none: "no connection" })[NetWatch.portalState] || ""
    readonly property bool connectivityCheck: NetWatch.portalState !== "" && NetWatch.portalState !== "unknown"
    property string proxyMode: "none"
    property string proxyHttpHost: ""
    property string proxyHttpPort: ""
    property string proxyHttpsHost: ""
    property string proxyHttpsPort: ""
    property string proxyIgnore: "localhost,127.0.0.1,::1"
    property string proxyNote: ""
    property string proxyEnvFile: ""
    // what the system has now (the last read of `nyxus-proxy status`), so Apply is offered only when
    // the fields say something else (it was offered with the proxy Off and nothing changed)
    property string proxySaved: ""
    readonly property string proxyNow: [page.proxyMode, page.proxyHttpHost, page.proxyHttpPort,
                                        page.proxyHttpsHost, page.proxyHttpsPort, page.proxyIgnore].join("\n")
    readonly property bool proxyDirty: page.proxyNow !== page.proxySaved

    // ══ TRK-4300 (items 6, 11, airplane) · NO TERMINAL FOR THE NETWORK ══
    // Airplane mode is the flyout's own mechanism (SidePanel.qml "Airplane"
    // pill): `nmcli radio all off|on` plus the BlueZ adapter, and the state
    // is read back the same way (both radios off). VPN rows come from
    // `nyxus-vpn --json` (both shipped copies: /usr/local/bin reports
    // `state: activated`, ~/.local/bin adds `active`), files come from the
    // shell's own picker (Files.qml `pick` IPC — the same one
    // nyxus-portal-filechooser drives). Details are read-only nmcli/iw.
    // Edits are `nmcli connection modify <UUID>` and, only when that
    // connection is the live one, `nmcli connection up <UUID>` — behind an
    // explicit two-tap Apply that says the link drops for a moment. Secrets
    // never sit in argv where nmcli allows otherwise: the hotspot password
    // goes in on stdin to a tiny sh and on to the nmcli editor, and an empty field lets
    // NetworkManager generate one (no secret in any argv at all). See the hotspot note.
    readonly property string hotspotName: "Nyxus hotspot"
    readonly property bool airplaneOn: NetWatch.airplaneOn
    readonly property bool airAvailable: NetWatch.airplaneAvailable

    property var vpnRows: []
    property bool vpnRead: false
    property bool vpnTool: true
    property string vpnNote: ""
    property string vpnListNote: ""        // the note that says the list could not be read: a good list takes it away again
    property string vpnBusyName: ""
    property string vpnEditName: ""      // the saved VPN whose Remove row is open
    // F8: the open VPN's sign-in. The password only ever goes out, on stdin (nyxus-vpn --login)
    property var vpnLogin: ({ can: false, user: "", saved: false })
    property string vpnUser: ""
    property string vpnPass: ""
    onVpnEditNameChanged: page.readVpnLogin()
    function readVpnLogin() {
        page.vpnLogin = { can: false, user: "", saved: false };
        page.vpnUser = ""; page.vpnPass = "";
        if (page.vpnEditName === "") return;
        vpnInfo.running = false;
        vpnInfo.command = ["env", page.execPath, "nyxus-vpn", "--login-info", page.vpnEditName];
        vpnInfo.running = true;
    }
    property string vpnKind: ""          // "wg" | "ovpn" while importing

    property var det: ({})               // active connection details
    property bool detRead: false
    property var conns: []               // [{ name, uuid, type, device }]
    property bool connsFail: false       // T-0242 fault 11: nmcli itself gave no list — unknown, not empty
    property var ethDevs: []             // [{ dev, state, conn }]
    property string wifiIf: ""
    property string editUuid: ""
    property var editCur: ({})           // what NetworkManager has stored
    property string ipMethod: "auto"
    property string ipAddr: ""
    property string ipPrefix: "24"
    property string ipGw: ""
    property string ipDns: ""
    property string metered: "unknown"
    property string editNote: ""
    property bool editFailed: false   // the last Apply was refused: say so on the Apply row itself, where the eye already is
    property string pskUuid: ""
    property string pskText: ""
    property string pskNote: ""
    property string hsSsid: ""
    property string hsPass: ""
    property string hsNote: ""

    readonly property var editConn: {
        for (var i = 0; i < page.conns.length; ++i)
            if (page.conns[i].uuid === page.editUuid)
                return page.conns[i];
        return null;
    }
    readonly property bool editActive: page.editConn !== null && page.editConn.device !== ""
    readonly property bool hotspotOn: {
        for (var i = 0; i < page.conns.length; ++i)
            if (page.conns[i].name === page.hotspotName && page.conns[i].device !== "")
                return true;
        return false;
    }
    readonly property var connOptions: page.conns.filter(function (c) {
        return c.name !== page.hotspotName;
    }).map(function (c) {
        return { value: c.uuid,
                 label: c.name + (c.device !== "" ? qsTr(" · connected") : ""),
                 sub: c.type === "802-3-ethernet" ? qsTr("Ethernet") : qsTr("Wi-Fi") };
    })

    // `nmcli -t` escapes ':' and '\' inside values; split on bare colons only.
    function nmSplit(line) {
        var out = [], cur = "";
        for (var i = 0; i < line.length; ++i) {
            var ch = line[i];
            if (ch === "\\" && i + 1 < line.length) { cur += line[i + 1]; ++i; }
            else if (ch === ":") { out.push(cur); cur = ""; }
            else cur += ch;
        }
        out.push(cur);
        return out;
    }
    function nmUnescape(v) { return String(v).replace(/\\(.)/g, "$1"); }

    function validIp4(s) {
        var m = /^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$/.exec(String(s).trim());
        if (!m)
            return false;
        for (var i = 1; i <= 4; ++i)
            if (parseInt(m[i], 10) > 255)
                return false;
        return true;
    }
    function dnsList(s) {
        var parts = String(s).split(/[\s,;]+/).filter(function (x) { return x !== ""; });
        return parts;
    }
    readonly property bool dnsOk: page.dnsList(page.ipDns).every(page.validIp4)
    readonly property bool editValid: {
        if (page.editConn === null || !page.dnsOk)
            return false;
        if (page.ipMethod !== "manual")
            return true;
        var p = parseInt(page.ipPrefix, 10);
        return page.validIp4(page.ipAddr) && /^\d{1,2}$/.test(page.ipPrefix.trim()) && p >= 1 && p <= 32
               && (page.ipGw.trim() === "" || page.validIp4(page.ipGw))
               && page.dnsList(page.ipDns).length > 0;
    }
    readonly property string editProblem: {
        if (page.editConn === null)
            return qsTr("Pick a saved connection first");
        if (!page.dnsOk)
            return qsTr("DNS servers must be IPv4 addresses, separated by commas");
        if (page.ipMethod !== "manual")
            return "";
        if (!page.validIp4(page.ipAddr))
            return qsTr("Enter an IPv4 address such as 192.168.1.50");
        var p = parseInt(page.ipPrefix, 10);
        if (!/^\d{1,2}$/.test(page.ipPrefix.trim()) || p < 1 || p > 32)
            return qsTr("Prefix is a number from 1 to 32 (24 = 255.255.255.0)");
        if (page.ipGw.trim() !== "" && !page.validIp4(page.ipGw))
            return qsTr("Gateway must be an IPv4 address");
        if (page.dnsList(page.ipDns).length === 0)
            return qsTr("Manual setup needs at least one DNS server");
        return "";
    }

    // what was loaded, so Apply / Undo are offered only once something was changed
    property string editSnap: ""
    readonly property string editNow: [page.ipMethod, page.ipAddr, page.ipPrefix, page.ipGw, page.ipDns, page.metered].join("\n")
    readonly property bool editDirty: page.editSnap !== "" && page.editNow !== page.editSnap
    function loadEdit(c) {
        page.editCur = c;
        page.ipMethod = c.method === "manual" ? "manual" : "auto";
        var a = String(c.addresses || "").split(",")[0].trim();
        var slash = a.indexOf("/");
        page.ipAddr = slash > 0 ? a.slice(0, slash) : a;
        page.ipPrefix = slash > 0 ? a.slice(slash + 1) : "24";
        page.ipGw = String(c.gateway || "");
        page.ipDns = page.dnsList(c.dns || "").join(", ");
        page.metered = c.metered === "yes" || c.metered === "no" ? c.metered : "unknown";
        page.editSnap = page.editNow;
        page.editFailed = false;
    }

    function readEdit() {
        if (page.editUuid === "")
            return;
        editRead.command = ["nmcli", "-t", "-f",
            "connection.id,connection.metered,ipv4.method,ipv4.addresses,ipv4.gateway,ipv4.dns",
            "connection", "show", page.editUuid];
        editRead.running = true;
    }

    function applyEdit() {
        if (!page.editValid || editWrite.running || editUp.running)
            return;
        var dns = page.dnsList(page.ipDns).join(",");
        var cmd = ["nmcli", "connection", "modify", page.editUuid];
        if (page.ipMethod === "manual")
            cmd = cmd.concat(["ipv4.method", "manual",
                              "ipv4.addresses", page.ipAddr.trim() + "/" + parseInt(page.ipPrefix, 10),
                              "ipv4.gateway", page.ipGw.trim(),
                              "ipv4.dns", dns,
                              "ipv4.ignore-auto-dns", "yes"]);
        else
            cmd = cmd.concat(["ipv4.method", "auto",
                              "ipv4.addresses", "",
                              "ipv4.gateway", "",
                              "ipv4.dns", dns,
                              "ipv4.ignore-auto-dns", dns !== "" ? "yes" : "no"]);
        cmd = cmd.concat(["connection.metered", page.metered]);
        page.editNote = "";
        page.editFailed = false;
        editWrite.command = cmd;
        editWrite.running = true;
    }

    function refreshNet(byUser) {
        // T-0239: the call the "Look for networks" button makes really asks the radio to scan;
        // before this it only re-read the last answer, so the button found nothing new (audit row 2).
        // T-0242 fault 3: only a scan the user asked for may put its failure into lastNote — the
        // background rescan after Forget/join/VPN work must never overwrite "Forgot X" with
        // "The scan did not run" (the forget DID run; the refused rescan is not its answer).
        if (Sys.hasWifi && Sys.wifiOn && !rescan.running) { page.scanSettled = false; rescan.wanted = byUser === true; rescan.running = true; }
        vpnProbe.fresh();
        page.readTailscale();
        hsInfoProc.running = hotspotOn;
        detailsProc.running = true;
        connList.running = true;
    }

    // the switch turns Tailscale up or down with this same program, and its answer is the state after it: never cut into
    function readTailscale() {
        if (tsProc.running) { tsProc.again = true; return; }
        tsProc.command = ["timeout", "-k", "2", "20", "python3", page.netIo, "vpn", "tailscale"];
        tsProc.running = true;
    }

    // Shell file picker → one path, or "" on cancel. Same IPC the portal uses.
    function pickFile(kind) {
        if (picker.running)
            return;
        page.pickTarget = "vpn-" + kind;
        page.vpnKind = kind;
        page.vpnNote = qsTr("Choose the file in the Files window…");
        picker.running = true;
    }

    function pickCert(slot) {
        if (picker.running)
            return;
        page.pickTarget = slot;
        page.lastNote = qsTr("Choose the certificate or key file in the Files window…");
        picker.running = true;
    }

    function resetEapForm() {
        page.eapMethod = "peap";
        page.eapPhase2 = "mschapv2";
        page.eapIdentity = "";
        page.eapAnonIdentity = "";
        page.eapCaCert = "";
        page.eapDomainMatch = "";
        page.eapNoVerifyCa = false;
        page.eapClientCert = "";
        page.eapPrivateKey = "";
        page.eapKeyPass = "";
        page._eapPayload = "";
    }

    readonly property bool joinOpen: page.joinName !== "" || page.joinHidden
    readonly property var _winFocus: page.Window.window ? page.Window.window.activeFocusItem : null
    readonly property bool _focusInJoinCard: {
        let it = page._winFocus;
        while (it) {
            if (it === joinCard)
                return true;
            it = it.parent;
        }
        return false;
    }
    readonly property bool _focusInChoiceOrInput: {
        const it = page._winFocus;
        if (!it)
            return false;
        if (it.cursorPosition !== undefined)
            return true;
        if (it.segmentLimit !== undefined && typeof it.select === "function")
            return true;
        return false;
    }

    function focusJoinField() {
        Qt.callLater(function () {
            if (!page.joinOpen)
                return;
            if (page.joinHidden && hiddenSsidField.visible)
                hiddenSsidField.focusField();
            else if (page.joinSecurity === "eap" && eapIdentityField.visible)
                eapIdentityField.focusField();
            else if (page.joinSecurity === "psk" && pw.visible)
                pw.focusField();
            else
                joinCard.forceActiveFocus();
        });
    }

    // Window-scoped Escape fallback when joinCard is open and focus stayed on Settings'
    // surface or a sibling SetRow (TapHandler does not move focus). Disabled while focus is
    // inside joinCard (joinCard.Keys.onEscapePressed handles it after any SetChoice dropdown),
    // on any SetChoice/TextInput (preserving dropdown Esc and sidebar search Esc), or while a
    // context menu is open.
    Shortcut {
        id: joinEsc
        sequence: "Escape"
        context: Qt.WindowShortcut
        enabled: page.visible && page.joinOpen && !Menu.open
                 && !page._focusInJoinCard && !page._focusInChoiceOrInput
        onActivated: page.cancelJoin()
    }

    // Page-level Escape catch: any focus inside SetPageNetwork (including joinCard fields,
    // SetChoice controls after their dropdown closes, or sibling rows) cancels joinCard
    // instead of bubbling up to Settings.qml's surface.Keys.onEscapePressed.
    Keys.onEscapePressed: function (event) {
        if (page.joinOpen) {
            page.cancelJoin();
            event.accepted = true;
        } else {
            event.accepted = false;
        }
    }

    function cancelJoin() {
        const hadFocus = page._focusInJoinCard;
        page.joinName = "";
        page.joinPass = "";
        page.joinHidden = false;
        page.hiddenName = "";
        page.joinSecurity = "psk";
        page.resetEapForm();
        if (hadFocus)
            page.forceActiveFocus();
    }

    function wifiIsEnterprise(n) {
        if (!n)
            return false;
        const s = n.security;
        if (s === WifiSecurityType.Wpa2Eap || s === WifiSecurityType.WpaEap
                || s === WifiSecurityType.Wpa3SuiteB192 || s === WifiSecurityType.DynamicWep)
            return true;
        if (typeof s === "string")
            return /(802[.\-]1x|\beap\b|enterprise|suite-b)/i.test(s);
        return false;
    }

    readonly property string joinTargetSsid: page.joinHidden ? page.hiddenName.trim() : page.joinName
    readonly property string joinMissing: {
        if (page.joinHidden && page.hiddenName.trim().length === 0)
            return qsTr("Type the network's name first");
        if (page.joinSecurity === "open")
            return "";
        if (page.joinSecurity === "psk") {
            if (page.joinPass.length === 0)
                return page.joinHidden
                    ? qsTr("Type the password first, or switch Security to Open")
                    : qsTr("Type the password first");
            return "";
        }
        if (page.eapIdentity.trim().length === 0)
            return qsTr("Type your username (identity) first");
        if (page.eapMethod === "tls") {
            const pk = page.eapPrivateKey.trim();
            if (pk.length === 0)
                return qsTr("Choose your private key file first");
            const isP12 = /\.(p12|pfx)$/i.test(pk);
            if (!isP12 && page.eapClientCert.trim().length === 0)
                return qsTr("Choose your client certificate file first");
            return "";
        }
        if (page.joinPass.length === 0)
            return qsTr("Type your password first");
        return "";
    }

    LiveMark { id: wifiMark; visible: false; actual: Sys.wifiOn }
    LiveMark { id: netActMark; visible: false; actual: page.ssidConnected(page.actSsid) }

    property bool wifiLive: Sys.wifiOn
    onWifiLiveChanged: {
        page.refreshNet();
        if (page.wifiLive)
            ipProc.running = true;
        else {
            page.ipv4 = "";
            page.linkSpeed = "";
        }
    }

    function ssidConnected(name) {
        if (!name)
            return false;
        for (var i = 0; i < page.nets.length; ++i)
            if (String(page.nets[i].name) === name)
                return !!page.nets[i].connected;
        return false;
    }

    function linkBits(ip, speed) {
        var bits = [];
        if (ip)
            bits.push(ip);
        if (speed)
            bits.push(speed);
        return bits.length ? bits.join(" · ") : qsTr("On this machine now");
    }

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

    // ONE SOURCE (suxyn batch 3, 2026-11-28). The list is Sys.wifiNetworks: the same scan of the same
    // NetworkManager devices the flyout and this page's WI-FI section read. The page used to walk
    // Quickshell.Networking itself, so it could say "Connected" to a network in one section and
    // "Looking for networks… / None in range" in the next, from two readings of one radio.
    readonly property var nets: {
        var src = Sys.wifiNetworks || [], out = [];
        for (var i = 0; i < src.length; ++i)
            if (src[i] && src[i].name)
                out.push(src[i]);
        out.sort(function (a, b) {
            if (!!a.connected !== !!b.connected)
                return a.connected ? -1 : 1;
            if (!!a.known !== !!b.known)
                return a.known ? -1 : 1;
            return page.sigPct(b) - page.sigPct(a);
        });
        return out;
    }
    // OTHER NETWORKS (approved StSettingsNetwork): every network in range but the joined one
    readonly property var otherNets: page.nets.filter(function (n) { return !n.connected; })

    // EACH NETWORK ONCE (coordinator, 2026-11-28). A saved network in range is a row of OTHER NETWORKS
    // ("… · saved"), the joined one is the WI-FI row; KNOWN NETWORKS lists only the saved Wi-Fi
    // profiles that are NOT in range now (from `nmcli connection show`, as the scan cannot see them).
    // It listed the joined network and every saved one in range a second time.
    readonly property var savedAway: {
        const inRange = {};
        for (let i = 0; i < page.nets.length; ++i)
            inRange[String(page.nets[i].name)] = true;
        return page.conns.filter(function (c) {
            return c.type === "802-11-wireless" && c.name !== page.hotspotName
                   && c.device === "" && !inRange[c.name] && !(page.wifiJoined && c.name === String(Sys.wifiName || ""));
        });
    }
    // the saved network in OTHER NETWORKS whose own rows (Connect, Forget) are open under it
    property string openNet: ""

    // ── audit-0908 · TWO SOURCES, TWO UNITS, ONE FORMAT STRING ──────────
    //
    // Quickshell's Networking module reports `signalStrength` as a FRACTION
    // on 0–1. nmcli's SIGNAL column is an INTEGER on 0–100. Both were being
    // rendered with `signalStrength + "%"`, so the connected network — the
    // one row anybody actually looks at — read **"0.78%"** on the owner's
    // screen while `nmcli … dev wifi list` said `example-wifi:100`.
    //
    // Normalise here, at the single place the number is read, and decide by
    // the entry's ORIGIN, never by guessing from the value: 1 is a legal
    // reading in both units (1% and 100%), so no threshold can tell them
    // apart. Any entry this page synthesises from nmcli must stamp
    // `sigUnit: "pct"` on itself; anything without that stamp came from the
    // module and is a fraction.
    function sigPct(n) {
        if (!n)
            return -1;
        if (n.sigUnit !== "pct") {
            // a module entry: Sys reads its fraction (the list comes from Sys, so does its unit)
            var q = Number(Sys.wifiPct(n));
            return isFinite(q) && q >= 0 ? Math.min(100, Math.round(q)) : -1;
        }
        var v = Number(n.signalStrength);
        if (!isFinite(v) || v < 0)
            return -1;
        var p = Math.round(v);
        return p > 100 ? 100 : p;
    }
    // the signal in words and as the house glyph's step (wifi-1..4), on the WI-FI row's four steps
    function sigWord(n) {
        var p = page.sigPct(n);
        return p < 0 ? "" : p >= 75 ? qsTr("strong signal") : p >= 50 ? qsTr("good signal")
             : p >= 25 ? qsTr("fair signal") : qsTr("weak signal");
    }
    function sigLevel(n) {
        var p = page.sigPct(n);
        return p >= 75 ? 4 : p >= 50 ? 3 : p >= 25 ? 2 : 1;
    }
    // a tap on a network: a saved one switches at once, an open one joins, a secured new one asks
    // for its password or Enterprise (802.1X) credentials here
    function joinNet(n) {
        if (!n || n.connected)
            return;
        const name = String(n.name);
        page.actSsid = name;
        if (n.known) {
            netActMark.request(true);
            Sys.wifiSwitch(name);
            ipProc.running = true;
        } else if (Sys.wifiIsOpen(n)) {
            netActMark.request(true);
            Sys.wifiJoin(name, "");
        } else {
            page.joinHidden = false;
            page.joinPass = "";
            page.resetEapForm();
            page.joinSecurity = page.wifiIsEnterprise(n) ? "eap" : "psk";
            page.joinName = name;
            page.focusJoinField();
        }
    }
    // The connection that carries the traffic, read from the default route (CONNECTION DETAILS).
    // `routeless`: that read came back with no route at all. `detFail` (T-0242 fault 11): `ip` or
    // nmcli themselves gave no answer, so the route facts are UNKNOWN, not absent — `detKnown`
    // is what every verdict drawn from this read must ask first.
    property bool detFail: false
    readonly property bool detKnown: page.detRead && !page.detFail
    readonly property bool routeless: page.detKnown && !page.det.dev

    function sigText(n) {
        var p = page.sigPct(n);
        return p >= 0 ? (p + "%") : "";
    }

    function wiredLabel(d) {
        if (!d)
            return qsTr("Wired");
        if (d.connected)
            return qsTr("Connected");
        return qsTr("Unplugged");
    }

    // Result of a shared Wi-Fi action (switch / disconnect / forget / join).
    Connections {
        target: Sys
        function onWifiErrChanged() {
            if (Sys.wifiErr.length) {
                page.lastNote = Sys.wifiErr;
                netActMark.fail();
            }
        }
        function onWifiNoteChanged() {
            if (Sys.wifiNote.length) {
                page.lastNote = Sys.wifiNote;
                if (Sys.wifiNote.indexOf("Connected to") === 0)
                    page.cancelJoin();
            }
        }
    }

    Process {
        id: joiner
        running: false
        // S-10: the password goes in on stdin (`--ask`), never on the command line where any
        // local user can read it from /proc/<pid>/cmdline.
        stdinEnabled: true
        command: page.joinPass.length > 0
            ? ["nmcli", "--ask", "device", "wifi", "connect", page.joinName]
            : ["nmcli", "device", "wifi", "connect", page.joinName]
        onStarted: { if (page.joinPass.length > 0) joiner.write(page.joinPass + "\n"); joiner.stdinEnabled = false; }
        onExited: function (code) {
            page.joinPass = "";
            if (code === 0) {
                page.lastNote = qsTr("Connected to %1").arg(page.joinName);
                page.joinName = "";
                ipProc.running = true;
            } else {
                page.lastNote = qsTr("Could not join · wrong password, or NetworkManager refused.");
                netActMark.fail();
            }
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
            page.refreshNet();
        }
    }

    // Joining a hidden network. `hidden yes` is what makes NetworkManager probe for a name it
    // cannot see in a scan; Sys.wifiJoin has no such argument, and Sys is not this page's to change.
    Process {
        id: hiddenJoin
        running: false
        stdinEnabled: true     // S-10: password on stdin (`nmcli --ask`), not on the command line
        onStarted: {
            if (page.joinSecurity === "psk" && page.joinPass.length > 0)
                hiddenJoin.write(page.joinPass + "\n");
            hiddenJoin.stdinEnabled = false;
        }
        stderr: StdioCollector { id: hiddenErr }
        onExited: function (code) {
            if (code === 0) {
                page.lastNote = qsTr("Connected to %1.").arg(page.hiddenName.trim());
                page.cancelJoin();
                ipProc.running = true;
                page.refreshNet();
            } else {
                const why = String(hiddenErr.text || "").trim().split("\n").pop();
                page.lastNote = why !== "" ? why : qsTr("Could not join that network (error %1).").arg(code);
                netActMark.fail();
            }
        }
    }

    // Joining a WPA-Enterprise (802.1X) network via net-io.py.
    // S-10: all parameters including password / private-key-password arrive on stdin as JSON,
    // never on any command-line argv.
    Process {
        id: eapJoin
        running: false
        stdinEnabled: true
        command: ["python3", page.netIo, "wifi", "enterprise-connect"]
        onStarted: {
            eapJoin.write(page._eapPayload);
            page._eapPayload = "";
            eapJoin.stdinEnabled = false;
        }
        stdout: StdioCollector {
            onStreamFinished: {
                let d = {};
                try {
                    d = JSON.parse(String(this.text || "{}"));
                } catch (e) {
                    d = { ok: false, error: qsTr("The Enterprise Wi-Fi helper did not answer.") };
                }
                page.joinPass = "";
                page.eapKeyPass = "";
                if (d.ok) {
                    page.lastNote = String(d.note || qsTr("Connected to %1.").arg(page.actSsid));
                    page.cancelJoin();
                    ipProc.running = true;
                    page.refreshNet();
                } else {
                    page.lastNote = String(d.error || qsTr("Could not join the Enterprise network."));
                    netActMark.fail();
                }
            }
        }
        onExited: function (code) {
            page._eapPayload = "";
            if (code !== 0 && page.lastNote === "") {
                page.joinPass = "";
                page.eapKeyPass = "";
                page.lastNote = qsTr("Could not join the Enterprise network (error %1).").arg(code);
                netActMark.fail();
            }
        }
    }

    // T-0239: a scan that has answered and found nothing is a settled fact, not an endless
    // "Looking…" — the row below the list switches wording once this turns true
    property bool scanSettled: false
    property bool proxyReadFail: false
    // T-0242 fault 10: a good `nyxus-proxy status` has answered at least once. Before that the proxy
    // state is UNKNOWN: Mode may not stand on "Off" and Apply may not be offered.
    property bool proxyGot: false
    readonly property bool proxyKnown: page.proxyGot && !page.proxyReadFail
    property bool vpnListFail: false
    Timer { id: scanSettle; interval: 3500; onTriggered: page.scanSettled = true }
    Process {
        id: rescan
        running: false
        // T-0242 fault 3: `wanted` = the user pressed Scan / Look for networks. A background rescan
        // (page open, after Forget or a join) that is refused says nothing: the note of the action
        // that asked for the refresh stands.
        property bool wanted: false
        command: ["nmcli", "device", "wifi", "rescan"]
        onExited: function (code) {
            if (code !== 0 && rescan.wanted)
                page.lastNote = qsTr("The scan did not run. There is no Wi-Fi device, or it was refused.");
            rescan.wanted = false;
            scanSettle.restart();
        }
    }

    Process {
        id: ipProc
        running: false
        // audit-0908 · THE LOOPBACK BUG. `nmcli -t -f a,b,c device show` prints
        // the fields in the order `-f` ASKS for them, not in block-header
        // order, so GENERAL.TYPE arrives AFTER the IP4.ADDRESS it describes:
        //
        //     IP4.ADDRESS[1]:192.0.2.197/24
        //     GENERAL.CONNECTION:example-wifi
        //     GENERAL.TYPE:wifi
        //
        //     IP4.ADDRESS[1]:127.0.0.1/8
        //     GENERAL.CONNECTION:lo
        //     GENERAL.TYPE:loopback
        //
        // The old line-at-a-time `w` flag therefore lagged one device — wlan0's
        // address was read while w was still 0, the wifi line then set w=1, and
        // the LOOPBACK's address is what got printed. Measured on the owner's
        // machine 2026-09-08: old program → 127.0.0.1, this one → the wifi
        // address. (Addresses and SSID above are RFC 5737 documentation
        // placeholders; the real capture is not in a public repository.)
        //
        // Read whole device BLOCKS (awk paragraph mode) so the type and the
        // address are looked at together, and never trust field order again.
        // The type test is an exact string compare so `wifi-p2p` cannot match.
        command: ["sh", "-c",
            // Measured 2026-09-10: GENERAL.SPEED is not a `device show` field
            // (nmcli rejects the whole -f list, so IPv4 went blank too).
            // CAPABILITIES.SPEED is the link readout this nmcli actually has.
            'nmcli -t -f IP4.ADDRESS,GENERAL.CONNECTION,CAPABILITIES.SPEED,GENERAL.TYPE device show 2>/dev/null '
          + '| awk \'BEGIN { RS = ""; FS = "\\n" } '
          + '{ t = ""; a = ""; s = ""; '
          + 'for (i = 1; i <= NF; i++) { '
          + 'if ($i == "GENERAL.TYPE:wifi") t = "wifi"; '
          + 'if (a == "" && $i ~ /^IP4\\.ADDRESS/) '
          + '{ a = $i; sub(/^[^:]*:/, "", a); sub(/\\/.*$/, "", a) } '
          + 'if (s == "" && $i ~ /^CAPABILITIES\\.SPEED/) '
          + '{ s = $i; sub(/^[^:]*:/, "", s) } } '
          + 'if (t == "wifi" && a != "") { print a "\\t" s; exit } }\'']
        stdout: StdioCollector {
            onStreamFinished: {
                var line = String(this.text).trim();
                var tab = line.indexOf("\t");
                if (tab < 0) {
                    page.ipv4 = line;
                    page.linkSpeed = "";
                    return;
                }
                page.ipv4 = line.slice(0, tab);
                var sp = line.slice(tab + 1).trim();
                if (sp === "" || sp === "unknown" || sp === "0"
                        || sp === "0 Mb/s" || sp === "0 Mbit/s")
                    sp = "";
                page.linkSpeed = sp;
            }
        }
    }

    Component.onDestruction: {
        page.hsQrRows = [];
        page.joinPass = "";
        page.eapKeyPass = "";
        page._eapPayload = "";
    }
    Component.onCompleted: {
        ipProc.running = true;
        proxyRead.running = true;
        page.refreshNet();
        // the list is fresh when the page opens, as the flyout's is (Sys.wifiScan on open): the
        // separate "Scan again" row is gone from the approved section
        if (Sys.hasWifi && Sys.wifiOn)
            rescan.running = true;
    }
    // T-0242 fault 10: shown again (the window kept the page alive), the page asks again — a proxy
    // read that failed must not leave "Off" standing for the rest of the session.
    onReshown: {
        if (!proxyRead.running && (!page.proxyGot || !page.proxyDirty))        // what is typed and not applied yet stays; without a first answer nothing was typed
            proxyRead.running = true;
        ipProc.running = true;
        // whether a VPN carries the traffic is a word about safety: none from before the page was left (VER-0561)
        page.vpnRead = false; page.vpnListFail = false; page.vpnRows = [];
        page.tsInfo = { installed: page.tsInfo.installed === true, reading: true };
        page.refreshNet();
    }

    function applyProxy() {
        if (proxyApply.running)
            return;
        proxyApply.command = ["env", page.execPath, "nyxus-proxy", "apply",
                              "--mode", page.proxyMode,
                              "--http-host", page.proxyHttpHost,
                              "--http-port", page.proxyHttpPort,
                              "--https-host", page.proxyHttpsHost,
                              "--https-port", page.proxyHttpsPort,
                              "--ignore", page.proxyIgnore];
        proxyApply.running = true;
    }

    Process {
        id: proxyRead
        running: false
        command: ["env", page.execPath, "nyxus-proxy", "status"]
        onExited: function (code) {
            // T-0239: a helper that died is not a proxy that is off (audit: failures read as Off).
            // T-0242 fault 10: the failure is a face of the Mode row itself (proxyReadFail), not
            // only a note; a good read is the only thing that clears it (never a plain exit 0,
            // which a garbage answer also has).
            if (code !== 0) { page.proxyReadFail = true; page.proxyNote = qsTr("The proxy helper could not be read, so nothing here is known."); }
        }
        stdout: StdioCollector {
            onStreamFinished: {
                if (String(this.text).trim() === "")
                    return;                        // an empty answer claims nothing
                try {
                    var j = JSON.parse(String(this.text || "{}"));
                    var wasFail = page.proxyReadFail;
                    page.proxyMode = j.mode || "none";
                    page.proxyHttpHost = j.httpHost || "";
                    page.proxyHttpPort = j.httpPort || "";
                    page.proxyHttpsHost = j.httpsHost || "";
                    page.proxyHttpsPort = j.httpsPort || "";
                    page.proxyIgnore = j.ignoreHosts || "localhost,127.0.0.1,::1";
                    page.proxyEnvFile = j.envFile || "";
                    page.proxySaved = page.proxyNow;
                    page.proxyGot = true;
                    page.proxyReadFail = false;
                    if (wasFail)
                        page.proxyNote = "";       // the stale failure words go with the failure
                } catch (e) {
                    page.proxyReadFail = true;
                    page.proxyNote = qsTr("Could not read proxy settings.");
                }
            }
        }
    }

    Process {
        id: proxyApply
        running: false
        command: ["env", page.execPath, "nyxus-proxy", "status"]
        onExited: function (code) {
            if (code !== 0)
                page.proxyNote = qsTr("The proxy change did not take; what the system had before still stands.");
            proxyRead.running = true;
        }
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text || "{}"));
                    page.proxyNote = j.note || "";
                } catch (e) {
                    page.proxyNote = qsTr("Proxy update finished.");
                }
            }
        }
    }

    Process {
        id: vpnProbe
        running: false
        // asked while it ran (after a connect, or the page was left and shown again): that answer began before, a new one
        // is taken. And it has a time limit: a list that never comes is a list that could not be read.
        property bool again: false
        property bool heard: false
        function fresh() { if (vpnProbe.running) vpnProbe.again = true; else vpnProbe.running = true; }
        onRunningChanged: {
            if (vpnProbe.running) vpnProbe.heard = false;
            else if (vpnProbe.again) { vpnProbe.again = false; vpnProbe.running = true; }
        }
        command: ["timeout", "-k", "2", "20", "python3", page.netIo, "vpn", "list"]
        // T-0242 fault 9: a helper that printed nothing has not answered — the exit handler marks
        // the read failed (vpnRead flips too, so the row stops saying "Reading…" for ever)
        onExited: function (code) {
            if (vpnProbe.again) return;
            if (code !== 0 || !vpnProbe.heard) { page.vpnRows = []; page.vpnListFail = true; page.vpnRead = true; }
        }
        stdout: StdioCollector {
            onStreamFinished: {
                if (vpnProbe.again || String(this.text).trim() === "")
                    return;                        // an empty answer claims nothing; the exit handler speaks
                vpnProbe.heard = true;
                page.vpnRead = true;
                page.vpnTool = true;
                try {
                    var d = JSON.parse(String(this.text || "{}"));
                    page.vpnListFail = d.ok === false && (d.rows || []).length === 0;
                    if (page.vpnListFail && d.error)
                        page.vpnNote = page.vpnListNote = qsTr("Could not read the VPN list: %1").arg(String(d.error));
                    if (!page.vpnListFail && page.vpnListNote !== "") {
                        if (page.vpnNote === page.vpnListNote) page.vpnNote = "";
                        page.vpnListNote = "";
                    }
                    page.vpnRows = (d.rows || []).map(function (r) {
                        return { name: String(r.name || ""), type: String(r.type || ""), on: r.active === true,
                                 busyState: false, kind: String(r.kind || ""), endpoint: String(r.endpoint || ""),
                                 autoconnect: r.autoconnect === true, route_all: r.route_all !== false };
                    });
                } catch (e) {
                    page.vpnRows = [];
                    page.vpnListFail = true;
                    page.vpnNote = page.vpnListNote = qsTr("Could not read the VPN list.");
                }
            }
        }
    }

    // per-VPN options and Tailscale, all through net-io.py
    Process {
        id: vpnSet
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                var d = {};
                try { d = JSON.parse(String(this.text || "{}")); } catch (e) { d = { ok: false, error: qsTr("The VPN helper did not answer.") }; }
                page.vpnNote = d.ok ? String(d.note || "") : String(d.error || qsTr("That was refused."));
                page.vpnBusyName = "";
                page.refreshNet();
            }
        }
    }
    Process {
        id: vpnInfo
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                var d = {};
                try { d = JSON.parse(String(this.text || "{}")); } catch (e) { return; }     // an older helper: no sign-in rows
                if (d.ok !== true || page.vpnEditName === "") return;
                page.vpnLogin = { can: d.can === true, user: String(d.user || ""), saved: d.saved === true };
                page.vpnUser = page.vpnLogin.user;
            }
        }
    }
    Process {
        id: vpnLoginSet
        property string text: ""
        running: false
        stdinEnabled: true
        onStarted: { vpnLoginSet.write(vpnLoginSet.text); vpnLoginSet.text = ""; vpnLoginSet.stdinEnabled = false; }
        stderr: StdioCollector { id: vpnLoginErr }
        onExited: function (code) {
            vpnLoginSet.stdinEnabled = true;
            var err = String(vpnLoginErr.text || "").trim().replace(/^nyxus-vpn: /, "");
            page.vpnNote = code === 0 ? qsTr("Sign-in saved for %1.").arg(page.vpnEditName) : err !== "" ? err : qsTr("The sign-in could not be saved.");
            if (code === 0) page.readVpnLogin();
        }
    }
    property var tsInfo: ({ installed: false })
    Process {
        id: tsProc
        running: false
        property bool again: false
        onRunningChanged: if (!tsProc.running && tsProc.again) { tsProc.again = false; page.readTailscale(); }
        stdout: StdioCollector {
            onStreamFinished: {
                if (tsProc.again) return;                // it began before the page was left: a new one is taken
                var had = page.tsInfo.installed === true, j = null;
                try { j = JSON.parse(String(this.text)); } catch (e) {}
                page.tsInfo = j !== null ? j : { installed: had, failed: true };     // no answer is not "not installed"
                if (page.tsInfo.installed && page.tsInfo.ok === false && page.tsInfo.error && page.tsInfo.running !== false)
                    page.vpnNote = qsTr("Tailscale: %1").arg(String(page.tsInfo.error));
            }
        }
    }
    Process {
        id: vpnAct
        running: false
        stderr: StdioCollector { id: vpnActErr }
        onExited: function (code) {
            var err = String(vpnActErr.text || "").trim().replace(/^nyxus-vpn: /, "");
            if (code !== 0)
                page.vpnNote = qsTr("%1 · %2").arg(page.vpnBusyName).arg(err !== "" ? err : ("exit " + code));
            else
                page.vpnNote = "";
            page.vpnBusyName = "";
            page.refreshNet();
        }
    }

    Process {
        id: picker
        running: false
        // A single reused result file under the runtime dir, truncated before
        // each pick (no temp litter, no rm). Files.qml writes the chosen
        // path, or __CANCEL__. Gives up after 10 minutes like the portal.
        command: ["sh", "-c",
            'out="${XDG_RUNTIME_DIR:-/tmp}/nyxus-settings-pick"; : > "$out" || exit 3; '
          + 'start="$HOME/Downloads"; [ -d "$start" ] || start="$HOME"; '
          + 'n=0; while :; do r=$(qs ipc call files pick "$out" "$start" 0 2>&1); rc=$?; '
          + '  [ $rc -eq 0 ] && [ "${r#*not found}" = "$r" ] && break; '
          + '  n=$((n+1)); [ $n -ge 6 ] && { echo __NOPICKER__; exit 0; }; '
          + '  [ $n -eq 1 ] && qs ipc call nyxus files >/dev/null 2>&1; sleep 0.5; done; '
          + 'i=0; while [ $i -lt 4000 ]; do [ -s "$out" ] && { head -n 1 "$out"; : > "$out"; exit 0; }; '
          + 'sleep 0.15; i=$((i+1)); done; echo __CANCEL__']
        stdout: StdioCollector {
            onStreamFinished: {
                const target = page.pickTarget;
                page.pickTarget = "";
                let p = String(this.text).trim();
                if (target.indexOf("eap-") === 0) {
                    if (p === "" || p === "__CANCEL__") {
                        page.lastNote = qsTr("File selection cancelled.");
                        return;
                    }
                    if (p === "__NOPICKER__") {
                        page.lastNote = qsTr("The Files picker did not open · type the file path directly.");
                        return;
                    }
                    if (p.indexOf("file://") === 0)
                        p = decodeURIComponent(p.slice(7));
                    if (target === "eap-ca")
                        page.eapCaCert = p;
                    else if (target === "eap-client")
                        page.eapClientCert = p;
                    else if (target === "eap-key")
                        page.eapPrivateKey = p;
                    page.lastNote = "";
                    return;
                }
                if (p === "" || p === "__CANCEL__") {
                    page.vpnNote = qsTr("Import cancelled.");
                    return;
                }
                if (p === "__NOPICKER__") {
                    page.vpnNote = qsTr("The Files picker did not open, so nothing was imported.");
                    return;
                }
                if (p.indexOf("file://") === 0)
                    p = decodeURIComponent(p.slice(7));
                const lower = p.toLowerCase();
                if (page.vpnKind === "wg" && !/\.conf$/.test(lower)) {
                    page.vpnNote = qsTr("A WireGuard file ends in .conf · %1 was not imported.").arg(p);
                    return;
                }
                if (page.vpnKind === "ovpn" && !/\.(ovpn|conf)$/.test(lower)) {
                    page.vpnNote = qsTr("An OpenVPN file ends in .ovpn · %1 was not imported.").arg(p);
                    return;
                }
                page.vpnNote = qsTr("Importing %1…").arg(p);
                vpnImport.command = ["python3", page.netIo, "vpn", "import", p];
                vpnImport.running = true;
            }
        }
    }

    Process {
        id: vpnImport
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                var d = {};
                try { d = JSON.parse(String(this.text || "{}")); } catch (e) { d = { ok: false, error: qsTr("The import helper did not answer.") }; }
                page.vpnNote = d.ok ? qsTr("%1 It is listed above, connect when you are ready.").arg(String(d.note || ""))
                                    : qsTr("Not imported: %1").arg(String(d.error || ""));
                page.refreshNet();
            }
        }
    }

    // The connection carrying the default route, and its live facts.
    // T-0242 fault 11: a dead `ip` is not "no default route", and a dead nmcli is not a device with
    // no facts. Each reader that gives no answer says so (ERR:ip / ERR:nmcli), and `detFail` keeps
    // the page from diagnosing "nothing reaches the internet" from a reading that never happened.
    Process {
        id: detailsProc
        running: false
        // with a time limit: a tool that never ends is a reading that failed (VER-0568)
        command: ["timeout", "-k", "2", "10", "sh", "-c",
            'if ! r=$(ip route show default 2>/dev/null); then echo ERR:ip; exit 0; fi; '
          + 'd=$(printf %s "$r" | awk \'{for(i=1;i<=NF;i++) if($i=="dev"){print $(i+1); exit}}\'); '
          + '[ -n "$d" ] || { echo none; exit 0; }; '
          + 'if ! n=$(nmcli -t -f GENERAL.DEVICE,GENERAL.TYPE,GENERAL.HWADDR,GENERAL.CONNECTION,GENERAL.CON-UUID,'
          + 'IP4.ADDRESS,IP4.GATEWAY,IP4.DNS,IP6.ADDRESS,CAPABILITIES.SPEED device show "$d" 2>/dev/null) || [ -z "$n" ]; '
          + 'then echo ERR:nmcli; else printf \'%s\\n\' "$n"; fi; '
          + 'command -v iw >/dev/null 2>&1 && iw dev "$d" link 2>/dev/null '
          + '| sed -n \'s/^[[:space:]]*tx bitrate: \\([0-9.]* [A-Za-z/]*\\).*/TXRATE:\\1/p; '
          + 's/^[[:space:]]*signal: \\(-\\{0,1\\}[0-9]* dBm\\).*/SIGNAL:\\1/p\'']
        stdout: StdioCollector {
            onStreamFinished: {
                var lines = String(this.text).split("\n");
                var d = { dns: [], ip6: [] };
                var fail = String(this.text).trim() === "";        // it always prints something; nothing = cut off
                for (var i = 0; i < lines.length; ++i) {
                    var l = lines[i];
                    if (l === "ERR:ip" || l === "ERR:nmcli") { fail = true; continue; }
                    var c = l.indexOf(":");
                    if (c < 0)
                        continue;
                    var k = l.slice(0, c), v = page.nmUnescape(l.slice(c + 1)).trim();
                    if (k === "GENERAL.DEVICE") d.dev = v;
                    else if (k === "GENERAL.TYPE") d.type = v;
                    else if (k === "GENERAL.HWADDR") d.mac = v;
                    else if (k === "GENERAL.CONNECTION") d.name = v;
                    else if (k === "GENERAL.CON-UUID") d.uuid = v;
                    else if (k.indexOf("IP4.ADDRESS") === 0 && !d.ip4) d.ip4 = v;
                    else if (k === "IP4.GATEWAY") d.gw = v;
                    else if (k.indexOf("IP4.DNS") === 0) d.dns.push(v);
                    else if (k.indexOf("IP6.ADDRESS") === 0 && v.indexOf("fe80") !== 0) d.ip6.push(v);
                    else if (k === "CAPABILITIES.SPEED") d.cap = v;
                    else if (k === "TXRATE") d.rate = v;
                    else if (k === "SIGNAL") d.signal = v;
                }
                page.det = d;
                page.detFail = fail;
                page.detRead = true;
                if (page.editUuid === "" && d.uuid) {
                    page.editUuid = d.uuid;
                    page.readEdit();
                } else if (page.editUuid === "" && page.connOptions.length > 0) {
                    // no route: the first saved connection (see connList)
                    page.editUuid = page.connOptions[0].value;
                    page.readEdit();
                }
            }
        }
    }

    // Saved Wi-Fi + Ethernet profiles, and Ethernet device states.
    // T-0242 fault 11: an nmcli that itself dies is not "no connections and no ports" — each of the
    // two lists marks its own failure (ERR: lines) and `connsFail` keeps the wired section from
    // claiming "No wired port was found on this computer" out of a reader that never answered.
    Process {
        id: connList
        running: false
        command: ["sh", "-c",
            'if c=$(nmcli -t -f NAME,UUID,TYPE,DEVICE connection show 2>/dev/null); then printf \'%s\\n\' "$c" | sed "/^$/d; s/^/C:/"; else echo ERR:conn; fi; '
          + 'if d=$(nmcli -t -f DEVICE,TYPE,STATE,CONNECTION device status 2>/dev/null); then printf \'%s\\n\' "$d" | sed "/^$/d; s/^/D:/"; else echo ERR:dev; fi; '
          + 'printf "H:%s\\n" "$(cat /etc/hostname 2>/dev/null)"']
        stdout: StdioCollector {
            onStreamFinished: {
                var lines = String(this.text).split("\n");
                var cs = [], es = [], wif = "", fail = false;
                for (var i = 0; i < lines.length; ++i) {
                    var l = lines[i];
                    if (l === "ERR:conn" || l === "ERR:dev") { fail = true; continue; }
                    if (l.indexOf("C:") === 0) {
                        var f = page.nmSplit(l.slice(2));
                        if (f.length >= 4 && (f[2] === "802-11-wireless" || f[2] === "802-3-ethernet"))
                            cs.push({ name: f[0], uuid: f[1], type: f[2], device: f[3] });
                    } else if (l.indexOf("D:") === 0) {
                        var g = page.nmSplit(l.slice(2));
                        if (g.length >= 4 && g[1] === "ethernet")
                            es.push({ dev: g[0], state: g[2], conn: g[3] });
                        if (g.length >= 2 && g[1] === "wifi" && wif === "")
                            wif = g[0];
                    } else if (l.indexOf("H:") === 0 && page.hsSsid === "" && l.slice(2).trim() !== "") {
                        page.hsSsid = l.slice(2).trim() + " hotspot";
                    }
                }
                cs.sort(function (a, b) {
                    if ((a.device !== "") !== (b.device !== ""))
                        return a.device !== "" ? -1 : 1;
                    return a.name.localeCompare(b.name);
                });
                page.conns = cs;
                page.ethDevs = es;
                page.wifiIf = wif;
                page.connsFail = fail;
                // "Network to edit" always names one: the connection carrying the traffic (set from the
                // details), else the first saved one, in-use first (the choice showed nothing selected
                // when no default route was read)
                var opts = page.connOptions;
                if (page.editUuid === "" && opts.length > 0 && !detailsProc.running && !page.det.uuid) {
                    page.editUuid = opts[0].value;
                    page.readEdit();
                }
            }
        }
    }

    Process {
        id: editRead
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                var lines = String(this.text).split("\n");
                var c = {};
                for (var i = 0; i < lines.length; ++i) {
                    var l = lines[i];
                    var k = l.indexOf(":");
                    if (k < 0)
                        continue;
                    var key = l.slice(0, k), v = page.nmUnescape(l.slice(k + 1)).trim();
                    if (key === "connection.id") c.name = v;
                    else if (key === "connection.metered") c.metered = v;
                    else if (key === "ipv4.method") c.method = v;
                    else if (key === "ipv4.addresses") c.addresses = v;
                    else if (key === "ipv4.gateway") c.gateway = v;
                    else if (key === "ipv4.dns") c.dns = v;
                }
                page.loadEdit(c);
            }
        }
    }

    Process {
        id: editWrite
        running: false
        stderr: StdioCollector { id: editWriteErr }
        onExited: function (code) {
            if (code !== 0) {
                page.editNote = qsTr("NetworkManager refused the change: %1").arg(
                    String(editWriteErr.text || "").trim() || ("exit " + code));
                // keep what was typed so it can be fixed and applied again; Undo still puts back the stored values
                page.editFailed = true;
                return;
            }
            if (page.editActive) {
                page.editNote = qsTr("Saved. Reconnecting…");
                editUp.command = ["nmcli", "-w", "30", "connection", "up", page.editUuid];
                editUp.running = true;
            } else {
                page.editNote = qsTr("Saved. It takes effect the next time this connection is used.");
                page.readEdit();
            }
        }
    }

    Process {
        id: editUp
        running: false
        stderr: StdioCollector { id: editUpErr }
        onExited: function (code) {
            page.editNote = code === 0
                ? qsTr("Saved and reconnected with the new settings.")
                : qsTr("Saved, but reconnecting failed: %1").arg(
                      String(editUpErr.text || "").trim() || ("exit " + code));
            page.readEdit();
            page.refreshNet();
            ipProc.running = true;
        }
    }

    // Read-only; NetworkManager may ask polkit before it hands a secret out.
    Process {
        id: pskProc
        running: false
        stdout: StdioCollector { id: pskOut }
        stderr: StdioCollector { id: pskErr }
        onExited: function (code) {
            var v = page.nmUnescape(String(pskOut.text || "").replace(/\n$/, ""));
            if (code === 0 && v !== "") {
                page.pskText = v;
                page.pskNote = "";
            } else {
                page.pskText = "";
                page.pskNote = code === 0
                    ? qsTr("No password is saved for this network. It may be open.")
                    : qsTr("The password could not be shown: %1").arg(
                          String(pskErr.text || "").trim() || ("exit " + code));
            }
        }
    }

    // ── hotspot extras: who is connected, the band, and the join-by-scanning code (net-io.py) ──
    property var hsInfo: ({ exists: false, active: false, clients: [], count: 0, band: "" })
    property bool hsQrOpen: false
    property var hsQrRows: []
    property string hsQrNote: ""
    Process {
        id: hsInfoProc
        running: false
        command: ["python3", page.netIo, "hotspot", "status"]
        stdout: StdioCollector {
            onStreamFinished: { try { page.hsInfo = JSON.parse(String(this.text || "{}")); } catch (e) { } }
        }
    }
    Process {
        id: hsQrProc
        running: false
        command: ["python3", page.netIo, "hotspot", "qr"]
        stdout: StdioCollector {
            onStreamFinished: {
                var d = {};
                try { d = JSON.parse(String(this.text || "{}")); } catch (e) { d = { ok: false, error: qsTr("The code helper did not answer.") }; }
                page.hsQrRows = d.ok ? d.rows : [];
                page.hsQrNote = d.ok ? "" : String(d.error || "");
            }
        }
    }
    Process {
        id: hsBandProc
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                var d = {};
                try { d = JSON.parse(String(this.text || "{}")); } catch (e) { d = { ok: false, error: qsTr("The helper did not answer.") }; }
                page.hsNote = d.ok ? (String(d.note || "") !== "" ? String(d.note) : qsTr("Band saved.")) : String(d.error || qsTr("The band was not changed."));
                hsInfoProc.running = true;
            }
        }
    }
    // while the hotspot is on and this page is open: who has joined (a local read, every 6 s)
    Timer {
        interval: 6000
        repeat: true
        running: page.hotspotOn && page.visible
        triggeredOnStart: true
        onTriggered: { if (!hsInfoProc.running) hsInfoProc.running = true; }
    }
    onHotspotOnChanged: { if (!hotspotOn) { page.hsQrOpen = false; page.hsQrRows = []; } hsInfoProc.running = true; }

    Process {
        id: hsStart
        running: false
        stdinEnabled: true
        // The password (if any) arrives on stdin, never on any argv. nmcli has no stdin form
        // for `hotspot`, so the hotspot starts with a generated password and the chosen one is
        // then set through the nmcli editor, fed on stdin (printf is a shell builtin), and the
        // profile is brought up again. (XDG_CACHE_HOME=/dev/null: nmcli's editor keeps a history of every line it
        // reads, this password too, in ~/.cache/nmcli-history.) An empty field keeps the generated one ("Show" reads it).
        // ifname only when the device list named one: NetworkManager picks the Wi-Fi device itself
        // otherwise, so the hotspot is offered whenever the page has Wi-Fi (Sys.hasWifi), the same
        // test as every other section (it hid while the name and password fields still showed)
        command: ["sh", "-c",
            'IFS= read -r p || p=""; nm=$2; '
          + 'if [ -n "$1" ]; then set -- ifname "$1" con-name "$2" ssid "$3"; else set -- con-name "$2" ssid "$3"; fi; '
          + 'nmcli -w 30 device wifi hotspot "$@" || exit $?; '
          + '[ -n "$p" ] || exit 0; '
          + 'printf "set wifi-sec.psk %s\\nsave persistent\\nquit\\nyes\\n" "$p" | XDG_CACHE_HOME=/dev/null nmcli connection edit id "$nm" >/dev/null '
          + '|| { echo "the hotspot is on with a generated password; setting yours failed" >&2; exit 1; }; '
          + 'exec nmcli -w 30 connection up id "$nm"',
            "sh", page.wifiIf, page.hotspotName, page.hsSsid]
        onStarted: {
            hsStart.write(page.hsPass + "\n");
            hsStart.stdinEnabled = false;
            page.hsPass = "";
        }
        stderr: StdioCollector { id: hsErr }
        onExited: function (code) {
            page.hsNote = code === 0
                ? qsTr("Hotspot is on. Use Show password below to see what other devices need.")
                : qsTr("The hotspot did not start: %1").arg(String(hsErr.text || "").trim() || ("exit " + code));
            page.refreshNet();
        }
    }

    Process {
        id: hsStop
        running: false
        command: ["nmcli", "connection", "down", "id", page.hotspotName]
        stderr: StdioCollector { id: hsStopErr }
        onExited: function (code) {
            page.hsNote = code === 0
                ? qsTr("Hotspot stopped. Wi-Fi will rejoin a saved network on its own.")
                : qsTr("Could not stop the hotspot: %1").arg(String(hsStopErr.text || "").trim() || ("exit " + code));
            page.refreshNet();
        }
    }

    // ══ THE POSTURE STAGE (T-0109): how this machine stands on the network, at one look ═══════════
    // One card over the page: a posture light in the look's own three status lights, the verdict in a word set large
    // beside it, the name of what carries the traffic, and a line of micro-pills (link, signal, lock, VPN, metered, proxy, hotspot,
    // airplane). Every word and figure is one the page already holds (the hero's readings, the VPN list, what
    // NetworkManager has stored for the connection in use): nothing is asked twice and nothing is made up. A pill
    // whose fact is not known is not shown. A tap, Space or Enter reads the network again through
    // page.refreshNet(), the call "Look for networks" makes.
    readonly property bool postureUp: page.wifiJoined || page.onWire
    // T-0242 fault 11: with the route read dead (detFail) nothing is diagnosed from it — only the
    // system's own connectivity check may still say "online".
    readonly property bool postureOnline: page.postureUp && !page.portal
                                          && (page.detKnown ? (!page.routeless && page.connectivityState !== "connected, no internet")
                                                            : NetWatch.portalState === "full")
    // joined, and the read of the route is in AND trusted, and nothing reaches out
    readonly property bool postureStranded: page.postureUp && page.detKnown && !page.postureOnline && !page.portal
    // on Wi-Fi with no lock on it: what is sent in the clear can be read nearby
    readonly property bool postureOpenAir: !page.onWire && page.wifiJoined && !!wifiInst.current && Sys.wifiIsOpen(wifiInst.current)
    readonly property var postureVpn: {
        for (var i = 0; i < page.vpnRows.length; ++i)
            if (page.vpnRows[i].on)
                return page.vpnRows[i];
        return null;
    }
    // "Metered" is NetworkManager's stored answer for ONE connection (`editCur`, read for `editUuid`). It is this
    // link's answer only while that connection is the one carrying the traffic; otherwise the pill is not shown.
    readonly property string postureMetered: {
        var live = String(page.det.uuid || "");
        if (live === "" || page.editUuid !== live || page.editSnap === "")
            return "";
        var m = String(page.editCur.metered || "");
        return m === "yes" || m === "no" ? m : "unknown";
    }
    // cool, warm, alert: stranded is the alert; a sign-in wall, an open network with no VPN over it, or every radio
    // off is the warm one; up is cool; not connected is the label's quiet ink (no light at all)
    readonly property color postureLight: page.postureStranded ? Theme.swaDangerMi
        : (page.portal || NetWatch.airplaneOn || (page.postureOpenAir && page.postureVpn === null)) ? Theme.swaWarnMi
        : page.postureUp ? Theme.swaOkMi : Theme.swLabel
    readonly property string postureWord: page.portal ? qsTr("Sign in needed") : page.postureOnline ? qsTr("Online")
        : page.postureUp ? (page.detKnown ? qsTr("No internet") : qsTr("Connected")) : qsTr("Offline")
    readonly property string postureName: page.onWire ? (String(page.det.name || "") !== "" ? String(page.det.name) : qsTr("Wired"))
        : page.wifiJoined ? String(Sys.wifiName) : NetWatch.airplaneOn ? qsTr("Airplane mode")
        : (Sys.hasWifi && !Sys.wifiOn) ? qsTr("Wi-Fi is off") : qsTr("Not connected")
    // the micro-pills: { label, value, tone } with tone "ok" (the cool light), "warn" (the warm one) or "" (no light)
    readonly property var posturePills: {
        var b = [];
        if (page.onWire)
            b.push({ label: qsTr("Wired"), value: page.heroRate, tone: "ok" });
        else if (page.wifiJoined) {
            b.push({ label: qsTr("Signal"), value: Math.round(Math.max(0, Math.min(1, wifiInst.qual)) * 100) + "%", tone: "" });
            b.push({ label: page.postureOpenAir ? qsTr("Open") : qsTr("Secured"), value: "", tone: page.postureOpenAir ? "warn" : "ok" });
        } else if (Sys.hasWifi)
            b.push({ label: qsTr("Wi-Fi"), value: Sys.wifiOn ? qsTr("On") : qsTr("Off"), tone: "" });
        if (page.vpnRead && page.vpnTool && !page.vpnListFail)
            b.push({ label: qsTr("VPN"), value: page.postureVpn !== null ? String(page.postureVpn.name)
                                               : page.vpnRows.length === 0 ? qsTr("None") : qsTr("Off"),
                     tone: page.postureVpn !== null ? "ok" : "" });
        if (page.postureMetered !== "")
            b.push({ label: qsTr("Metered connection"), value: page.postureMetered === "yes" ? qsTr("Yes")
                                               : page.postureMetered === "no" ? qsTr("No") : qsTr("Automatic"),
                     tone: page.postureMetered === "yes" ? "warn" : "" });
        if (page.proxyKnown && !page.proxyDirty && page.proxyMode === "manual")
            b.push({ label: qsTr("Proxy"), value: qsTr("Manual"), tone: "" });
        if (page.hotspotOn)
            b.push({ label: qsTr("Hotspot"), value: qsTr("On"), tone: "ok" });
        if (NetWatch.airplaneOn)
            b.push({ label: qsTr("Airplane mode"), value: qsTr("On"), tone: "warn" });
        return b;
    }
    Item {
        id: netPosture
        Layout.fillWidth: true
        // T-0229: the stage wears the Board's frame like the hero's ledger under it and every section of the page (T-0218
        // framed the ledger and left the stage bare): two cards of the one centerpiece, a section's gap apart
        readonly property int brow: Theme.mxBleed ? Theme.s5 : 0          // the frame's line runs above what the stage shows
        implicitHeight: postureCol.implicitHeight + 2 * Theme.s5 + netPosture.brow
        readonly property bool lit: postureHov.hovered || netPosture.activeFocus

        activeFocusOnTab: true
        Accessible.role: Accessible.Button
        Accessible.name: page.postureName + ", " + page.postureWord
        Accessible.description: qsTr("Look for networks")
        Accessible.focusable: true
        Accessible.onPressAction: page.refreshNet(true)
        Keys.onPressed: function (ev) {
            if (ev.key === Qt.Key_Space || ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) { page.refreshNet(true); ev.accepted = true; }
        }
        scale: postureTap.pressed ? 0.985 : 1
        Behavior on scale { NumberAnimation { duration: Theme.durInstant; easing.type: Easing.OutQuad } }
        HoverHandler { id: postureHov; cursorShape: Qt.PointingHandCursor }
        TapHandler { id: postureTap; onTapped: page.refreshNet(true) }

        // the ground: the kit's own tile pool under the live look (printed on the one glass, it deepens under the
        // hand), the old look's sunk plate otherwise
        MbPool { visible: Theme.mxBleed; anchors.fill: parent; kind: "tile"; radius: Theme.r2; hover: netPosture.lit; pressed: postureTap.pressed }
        Rectangle { visible: !Theme.mxBleed; anchors.fill: parent; radius: Theme.r2; color: Theme.surface; border.width: Theme.hair; border.color: Theme.seamInk }
        BoardFrame { anchors.fill: parent; capH: 20; title: qsTranslate("SetHero", "Overview"); lit: netPosture.lit }     // T-0229: the Board's line, as every section has it
        // the light along the top, in the colour of the posture: it wakes under the hand and is gone before the corners
        // (the old look's; on the black glass the frame's line is the one line, and the lamp carries the colour)
        Rectangle {
            id: postureRule
            visible: !Theme.mxBleed
            x: Theme.s6
            width: parent.width - 2 * Theme.s6
            height: 1
            opacity: postureTap.pressed ? 1 : (netPosture.lit ? 0.9 : 0.5)
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0.0; color: Theme.soften(page.postureLight, 0) }
                GradientStop { position: 0.5; color: Theme.soften(page.postureLight, 0.8) }
                GradientStop { position: 1.0; color: Theme.soften(page.postureLight, 0) }
            }
            Behavior on opacity { NumberAnimation { duration: Theme.durHover } }
        }
        FocusRing { anchors.fill: parent; active: netPosture.activeFocus; radius: Theme.r2 }

        Column {
            id: postureCol
            x: Theme.s6
            y: Theme.s5 + netPosture.brow
            width: parent.width - 2 * Theme.s6
            spacing: Theme.s4
            RowLayout {
                width: parent.width
                spacing: Theme.s5
                // the posture light, and its halo: the same light, wider and faint. It beats once when the verdict changes.
                Item {
                    Layout.alignment: Qt.AlignVCenter
                    implicitWidth: 20; implicitHeight: 20
                    Rectangle {
                        id: postureHalo
                        anchors.centerIn: parent
                        width: 20; height: 20; radius: 10
                        color: Theme.soften(page.postureLight, netPosture.lit ? 0.26 : 0.16)
                        Behavior on color { ColorAnimation { duration: Theme.durHover } }
                    }
                    Rectangle {
                        id: postureLamp
                        anchors.centerIn: parent
                        width: 8; height: 8; radius: 4
                        color: page.postureLight
                        Behavior on color { ColorAnimation { duration: Theme.durQuick } }
                    }
                    SequentialAnimation {
                        id: postureBeat
                        NumberAnimation { target: postureHalo; property: "scale"; to: 1.5; duration: Theme.durQuick; easing.type: Easing.OutQuad }
                        NumberAnimation { target: postureHalo; property: "scale"; to: 1; duration: Theme.durSettle; easing.type: Easing.OutCubic }
                    }
                    Connections {
                        target: page
                        function onPostureWordChanged() { postureBeat.restart(); }
                    }
                }
                Column {
                    Layout.fillWidth: true
                    Layout.alignment: Qt.AlignVCenter
                    spacing: Theme.s1
                    Text {
                        width: parent.width
                        renderType: Theme.textCrisp
                        textFormat: Text.PlainText
                        text: qsTr("Connection")
                        color: Theme.swLabel
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tMicro
                        font.weight: Theme.wStrong
                        font.capitalization: Font.AllUppercase
                        font.letterSpacing: Theme.trackMicro
                        elide: Text.ElideRight
                    }
                    // the verdict, set large beside its light: the hero under the stage says WHAT carries the traffic,
                    // the stage says how it stands
                    Text {
                        id: postureTitle
                        width: parent.width
                        renderType: Theme.textCrisp
                        textFormat: Text.PlainText
                        text: page.postureWord
                        color: Theme.swText
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tTitle
                        font.weight: Theme.wStrong
                        elide: Text.ElideRight
                    }
                }
                // what carries the traffic, and the mark that a tap reads again (it brightens while the read runs)
                Text {
                    Layout.alignment: Qt.AlignVCenter
                    Layout.maximumWidth: Math.round(postureCol.width * 0.45)
                    renderType: Theme.textCrisp
                    textFormat: Text.PlainText          // a network's name is an outside string
                    text: page.postureName
                    color: netPosture.lit ? Theme.swText : Theme.swLabel
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tLabel
                    font.weight: Theme.wStrong
                    elide: Text.ElideRight
                    Behavior on color { ColorAnimation { duration: Theme.durHover } }
                }
                NyxIcon {
                    Layout.alignment: Qt.AlignVCenter
                    name: "refresh"; size: 14
                    color: Theme.swLabel
                    opacity: detailsProc.running ? 1 : (netPosture.lit ? 0.9 : 0.35)
                    Behavior on opacity { NumberAnimation { duration: Theme.durHover } }
                }
            }
            Flow {
                id: posturePillRow
                width: parent.width
                spacing: Theme.s3
                visible: page.posturePills.length > 0
                Repeater {
                    model: page.posturePills
                    delegate: Rectangle {
                        id: pill
                        required property var modelData
                        readonly property color light: pill.modelData.tone === "ok" ? Theme.swaOkMi
                                                     : pill.modelData.tone === "warn" ? Theme.swaWarnMi : Theme.swLabel
                        width: pillRow.implicitWidth + 2 * Theme.s4
                        height: 22
                        radius: 11
                        color: Theme.mbA(netPosture.lit ? 0.07 : 0.04)
                        border.width: Theme.hair
                        border.color: Theme.mbA(netPosture.lit ? 0.16 : 0.09)
                        Behavior on color { ColorAnimation { duration: Theme.durHover } }
                        Row {
                            id: pillRow
                            anchors.centerIn: parent
                            spacing: Theme.s2
                            Rectangle {
                                anchors.verticalCenter: parent.verticalCenter
                                width: 5; height: 5; radius: 2.5
                                visible: pill.modelData.tone !== ""
                                color: pill.light
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                renderType: Theme.textCrisp
                                textFormat: Text.PlainText
                                text: pill.modelData.label
                                color: Theme.swLabel
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tCaption
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                visible: text !== ""
                                renderType: Theme.textCrisp
                                textFormat: Text.PlainText      // a VPN's name is an outside string
                                text: String(pill.modelData.value)
                                color: Theme.swText
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tCaption
                                font.weight: Theme.wStrong
                                font.features: ({ "tnum": 1 })
                            }
                        }
                    }
                }
            }
        }
    }

    // ══ THE APPROVED ORDER (redesign build phase, 2026-11-28) ═══════════════════════
    // .preview-home/shell/StSettingsNetwork.qml: WI-FI · OTHER NETWORKS · WIRED · VPN ·
    // AIRPLANE MODE. The page used to open on a CONNECTION hero, then Airplane mode,
    // Captive portal and Proxy, with the networks themselves a screen and a half down.
    // Nothing was removed: every section below the approved five is still here, after them.
    // ══ settings-hub-1211 · THE HERO (black from the glass): what you are connected through, and how well ══
    readonly property bool onWire: page.det.type === "ethernet"
    readonly property string heroRate: page.onWire ? String(page.det.cap || "") : String(page.det.rate || "")
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed; visible: active
        sourceComponent: SetHero {
            id: netHero
            readonly property bool up: page.wifiJoined || page.onWire
            readonly property real q: Math.max(0, Math.min(1, wifiInst.qual))
            // T-0242 fault 11: the same gate as the posture stage — a dead route read may not stand in for "online" or "no internet"
            readonly property bool online: netHero.up && !page.portal
                                           && (page.detKnown ? (!page.routeless && page.connectivityState !== "connected, no internet")
                                                             : NetWatch.portalState === "full")
            art: page.onWire ? "wired" : NetWatch.airplaneOn ? "plane" : "wifi"; artState: ({ on: netHero.up, v: page.wifiJoined ? Math.round(netHero.q * 20) / 20 : 0 })
            title: page.onWire ? (String(page.det.name || "") !== "" ? String(page.det.name) : qsTr("Wired")) : page.wifiJoined ? Sys.wifiName : NetWatch.airplaneOn ? qsTr("Airplane mode") : !Sys.hasWifi ? qsTr("Not connected") : !Sys.wifiOn ? qsTr("Wi-Fi is off") : qsTr("Not connected")
            status: page.portal ? qsTr("Sign in needed") : netHero.online ? qsTr("Online") : netHero.up ? (page.detKnown ? qsTr("No internet") : qsTr("Connected")) : qsTr("Offline")
            statusTone: page.portal || (netHero.up && page.detKnown && !netHero.online) ? "hot" : netHero.up ? "ok" : "dim"
            sub: netHero.up ? [page.onWire ? qsTr("By cable") : wifiInst.current && Sys.wifiIsOpen(wifiInst.current) ? qsTr("Open network: others nearby can read what is not encrypted") : wifiInst.current && page.wifiIsEnterprise(wifiInst.current) ? qsTr("Secured with Enterprise (802.1X)") : qsTr("Secured with a password"), String(page.det.dev || "")].filter(function (x) { return x !== ""; }).join(" · ")
                 : NetWatch.airplaneOn ? qsTr("Every radio is off") : Sys.hasWifi && Sys.wifiOn ? (page.otherNets.length > 0 ? qsTr("%1 networks in range").arg(page.otherNets.length) : qsTr("Looking for networks…")) : qsTr("Plug in a cable or turn Wi-Fi on")
            reads: !netHero.up ? [] : [
                page.onWire ? { label: qsTr("Cable"), value: qsTr("Plugged in"), note: page.heroRate !== "" ? page.heroRate : "" }
                            : { label: qsTr("Signal"), value: String(Math.round(netHero.q * 100)), unit: "%", frac: netHero.q, note: String(wifiInst.signalWord).charAt(0).toUpperCase() + String(wifiInst.signalWord).slice(1) + (page.det.signal ? " · " + page.det.signal : "") },
                { label: qsTr("Link speed"), value: /^[\d.]+/.test(page.heroRate) ? String(Math.round(parseFloat(page.heroRate))) : "", unit: "Mb/s", note: page.onWire ? qsTr("agreed with the router") : qsTr("to the router, now") },
                { label: qsTr("Traffic"), value: String(Sys.netText).replace(/\s*[A-Za-z\/]+$/, ""), unit: String(Sys.netText).replace(/^[\d.,—]+\s*/, ""), spark: Sys.histNet, note: qsTr("these last few minutes") },
                { label: qsTr("Address"), value: String(page.det.ip4 || "").replace(/\/\d+$/, ""), words: true, note: page.det.gw ? qsTr("through %1").arg(page.det.gw) : page.detFail ? qsTr("could not be read") : page.detRead ? qsTr("no way out found") : qsTr("Reading…") } ]
            problem: page.portal ? qsTr("This network wants you to sign in before it lets you online.") : ""
            note: netHero.up && page.detKnown && !netHero.online && !page.portal ? qsTr("You are joined, but nothing reaches the internet. Restarting the router usually fixes this.")
                  : netHero.up && page.detFail ? qsTr("Whether anything reaches the internet could not be checked just now.") : ""
            SetButton { visible: page.portal; primary: true; icon: "globe"; text: qsTr("Open the sign-in page"); onClicked: NetWatch.portalOpen() }
            SetButton { visible: Sys.hasWifi && !Sys.wifiOn && !NetWatch.airplaneOn; primary: true; icon: "wifi"; text: qsTr("Turn Wi-Fi on"); onClicked: { wifiMark.request(true); Sys.toggleWifi(); } }
            SetButton { visible: Sys.hasWifi && Sys.wifiOn; icon: "refresh"; text: qsTr("Look for networks"); onClicked: page.refreshNet(true) }
            SetButton { visible: page.airAvailable; icon: "bolt"; text: NetWatch.airplaneOn ? qsTr("Leave airplane mode") : qsTr("Airplane mode"); busy: NetWatch.apBusy; onClicked: NetWatch.airplaneToggle() }
            SetButton { icon: "share"; text: qsTr("File sharing"); onClicked: Bus.openSettings("sharing") }
        }
    }
    SetInstWifi {
        id: wifiInst
        radioPending: wifiMark.pending
        radioFailed: wifiMark.failed
        noInternet: page.wifiJoined && page.routeless
        onRadioToggle: {
            wifiMark.request(!Sys.wifiOn);
            Sys.toggleWifi();
        }
    }

    // ══ net-path-1212 · THE WAY OUT: this computer, the router, the internet, and how far the light gets ══
    SetCard {
        visible: Theme.mxBleed
        heading: qsTr("The way out")
        summary: wayOut.verdict
        summaryTone: wayOut.broken ? "hot" : wayOut.online ? "ok" : "dim"
        tone: page.tone
        Item {
            Layout.fillWidth: true
            implicitHeight: wayOut.implicitHeight + 2 * Theme.s5
            SetNetPath {
                id: wayOut
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: Theme.s5 }
                up: page.wifiJoined || page.onWire
                wired: page.onWire
                quality: Math.max(0, Math.min(1, wifiInst.qual))
                linkName: page.onWire ? String(page.det.name || "") : (page.wifiJoined ? String(Sys.wifiName) : "")
                rate: /^[\d.]+/.test(page.heroRate) ? page.heroRate : ""
                address: String(page.det.ip4 || "").replace(/\/\d+$/, "")
                gateway: String(page.det.gw || "")
                names: page.det.dns && page.det.dns.length ? page.det.dns : []
                reach: page.portal ? "portal" : NetWatch.portalState === "full" ? "online" : NetWatch.portalState === "limited" ? "limited"
                     : NetWatch.portalState === "portal" ? "portal" : ""
                airplane: NetWatch.airplaneOn
                known: page.detKnown
                failed: page.detRead && page.detFail
            }
        }
    }

    SetCard {
        heading: qsTr("Sign in to this network")
        tone: page.tone
        visible: page.portal
        note: qsTr("Hotel, airport and cafe Wi-Fi look connected until you sign in on a web page. Signing in happens in a small window of its own, so nothing you are logged into is involved.")

        SetIceFace {
            kicker: qsTr("SIGN-IN")
            caption: NetWatch.portalSsid !== "" ? qsTr("%1 is waiting for you to sign in").arg(NetWatch.portalSsid) : qsTr("This network is waiting for a sign-in")
            SetButton {
                text: qsTr("Sign in…")
                primary: true
                tone: page.tone
                busy: NetWatch.portalBusy
                onClicked: NetWatch.portalOpen()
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
        heading: qsTr("Other networks")
        // as approved: how many networks are in range (the joined one counted), and no chip while
        // nothing has answered the scan (the row below says "Looking for networks…")
        summary: page.nets.length > 0 ? qsTr("%1 in range").arg(page.nets.length) : ""
        summaryTone: "dim"
        tone: page.tone
        bare: true         // the rows draw their own cards; none behind a network's group of rows
        visible: Sys.hasWifi && Sys.wifiOn
        note: qsTr("A new network asks for its password or Enterprise (802.1X) login here, and it is remembered for next time.")

        // ONE ROW PER NETWORK, as the approved page draws them: the name, "Open", "Enterprise (802.1X)" or "Secured"
        // and the signal in words, the network's own disc (its strength in the house signal glyph, a lock
        // when secured) and the arrow.
        Repeater {
            model: page.otherNets
            delegate: ColumnLayout {
                id: onet
                required property var modelData
                readonly property bool isOpen: Sys.wifiIsOpen(onet.modelData)
                readonly property bool isEnterprise: page.wifiIsEnterprise(onet.modelData)
                readonly property bool saved: !!onet.modelData.known
                readonly property string name: String(onet.modelData.name)
                Layout.fillWidth: true
                spacing: Theme.s2
                SetRow {
                    title: onet.name
                    sub: {
                        const bits = [onet.isOpen ? qsTr("Open")
                                      : onet.isEnterprise ? qsTr("Enterprise (802.1X)")
                                      : qsTr("Secured")];
                        const w = page.sigWord(onet.modelData);
                        if (w !== "") bits.push(w);
                        if (onet.saved) bits.push(qsTr("saved"));
                        return bits.join(" · ");
                    }
                    lead: SetInstWifi.WifiDisc { level: page.sigLevel(onet.modelData); secured: !onet.isOpen }
                    navigates: true
                    menuRows: [ { label: qsTr("Scan again"), action: function () { rescan.wanted = true; rescan.running = true; } } ]
                    // a saved network opens its own rows (Connect, Forget); a new one joins or asks
                    onActivated: {
                        if (onet.saved) page.openNet = page.openNet === onet.name ? "" : onet.name;
                        else page.joinNet(onet.modelData);
                    }
                }
                SetRow {
                    visible: onet.saved && page.openNet === onet.name
                    icon: "wifi"
                    title: qsTr("Connect to %1").arg(onet.name)
                    sub: qsTr("Its password is saved")
                    SetButton {
                        text: qsTr("Connect")
                        tone: page.tone
                        busy: Sys.wifiBusy && Sys.wifiBusyName === onet.name
                        onClicked: { page.openNet = ""; page.joinNet(onet.modelData); }
                    }
                }
                SetRow {
                    visible: onet.saved && page.openNet === onet.name
                    icon: "trash"
                    title: qsTr("Forget %1").arg(onet.name)
                    sub: qsTr("Removes its saved password · it asks again next time")
                    SetButton {
                        text: qsTr("Forget")
                        danger: true
                        confirmText: qsTr("Forget %1").arg(onet.name)
                        tone: page.tone
                        busy: Sys.wifiBusy && Sys.wifiBusyKind === "forget" && Sys.wifiBusyName === onet.name
                        onClicked: { page.openNet = ""; page.forgetName = onet.name; Sys.wifiForget(onet.name); }
                    }
                }
            }
        }

        // empty states, as rows that say what is going on; the scan is offered where the list is empty
        SetRow {
            visible: page.nets.length === 0
            disc: "network-wireless"
            title: rescan.running || !page.scanSettled ? qsTr("Looking for networks…") : qsTr("No networks found")
            sub: rescan.running ? qsTr("Scanning now")
                 : page.scanSettled ? qsTr("The scan finished and nothing answered. Moving nearer the router can help.")
                 : qsTr("Nothing has answered the scan yet")
            SetButton {
                text: qsTr("Scan")
                tone: page.tone
                busy: rescan.running
                onClicked: { rescan.wanted = true; rescan.running = true; }
            }
        }
        SetRow {
            visible: page.nets.length > 0 && page.otherNets.length === 0
            disc: "network-wireless"
            title: qsTr("No other networks in range")
            sub: qsTr("Only the network you are on answered the scan")
            SetButton {
                text: qsTr("Scan")
                tone: page.tone
                busy: rescan.running
                onClicked: { rescan.wanted = true; rescan.running = true; }
            }
        }

        // GAP-02 #1, and a row of the approved page: a network that does not announce itself
        SetRow {
            disc: "network-wireless"
            title: qsTr("Join a hidden network")
            sub: qsTr("Type the name yourself · password, open or Enterprise (802.1X)")
            navigates: true
            onActivated: {
                page.joinName = "";
                page.joinPass = "";
                page.hiddenName = "";
                page.resetEapForm();
                page.joinSecurity = "psk";
                page.joinHidden = true;
                page.focusJoinField();
            }
        }

        // what the last join, switch, forget or scan said: shown here when the Join card is closed
        SetIceFace {
            visible: page.lastNote !== "" && page.joinName === "" && !page.joinHidden
            compact: true
            icon: "note"       // the house note (the "i" disc draws its ink in an accent, off-family: P4)
            kicker: qsTr("NOTE")
            caption: page.lastNote
        }
    }

    SetCard {
        id: joinCard
        heading: qsTr("Join a network")
        tone: page.tone
        visible: page.joinOpen
        note: page.joinSecurity === "eap"
              ? qsTr("Enterprise credentials are sent directly to NetworkManager and never passed on a command line.")
              : qsTr("The password goes to NetworkManager, which remembers it for this network.")
        Keys.onEscapePressed: function (event) {
            if (!page.joinOpen) {
                event.accepted = false;
                return;
            }
            page.cancelJoin();
            event.accepted = true;
        }

        // the network being joined; Cancel is on its own row (the buttons stood loose under the card)
        SetIceFace {
            kicker: qsTr("JOIN")
            caption: page.joinHidden ? qsTr("A hidden network") : page.joinName
            detail: page.joinSecurity === "eap"
                    ? qsTr("WPA-Enterprise (802.1X) credentials")
                    : page.joinHidden
                      ? (page.joinSecurity === "open"
                         ? qsTr("Hidden open network · no password")
                         : qsTr("Hidden network name and password"))
                      : qsTr("Network password")
            attention: (netActMark.pending || netActMark.failed || eapJoin.running)
                       && page.actSsid === page.joinTargetSsid
            SetButton {
                text: qsTr("Cancel")
                tone: page.tone
                onClicked: page.cancelJoin()
            }
        }

        SetRow {
            visible: page.joinHidden
            disc: "network-wireless"
            title: qsTr("Network name")
            SetField {
                id: hiddenSsidField
                width: 280
                placeholder: qsTr("The name (SSID), exactly")
                text: page.hiddenName
                onEdited: function (t) { page.hiddenName = t; }
            }
        }

        SetRow {
            icon: "shield"
            title: qsTr("Security")
            sub: page.joinSecurity === "eap"
                 ? qsTr("WPA-Enterprise (802.1X) · campus or office sign-in")
                 : page.joinSecurity === "open"
                   ? qsTr("No password · unencrypted network")
                   : qsTr("WPA / WPA2 / WPA3 personal password")
            SetChoice {
                id: joinSecChoice
                tone: page.tone
                value: page.joinSecurity
                options: page.joinHidden
                    ? [ { value: "psk", label: qsTr("Password") },
                        { value: "open", label: qsTr("Open") },
                        { value: "eap", label: qsTr("Enterprise (802.1X)") } ]
                    : [ { value: "psk", label: qsTr("Password") },
                        { value: "eap", label: qsTr("Enterprise (802.1X)") } ]
                onChosen: function (v) {
                    page.joinSecurity = String(v);
                    if (page.joinSecurity === "open") {
                        page.joinPass = "";
                        page.eapKeyPass = "";
                    }
                    joinSecChoice.value = Qt.binding(function () { return page.joinSecurity; });
                    if (page.joinSecurity === "open" || !page._focusInJoinCard)
                        page.focusJoinField();
                }
            }
        }

        SetRow {
            visible: page.joinSecurity === "eap"
            icon: "gear"
            title: qsTr("EAP method")
            sub: page.eapMethod === "tls"
                 ? qsTr("Client certificate authentication")
                 : page.eapMethod === "ttls"
                   ? qsTr("Tunneled TLS with username and password")
                   : qsTr("Protected EAP with username and password")
            SetChoice {
                id: eapMethodChoice
                tone: page.tone
                value: page.eapMethod
                options: [
                    { value: "peap", label: qsTr("PEAP") },
                    { value: "ttls", label: qsTr("TTLS") },
                    { value: "tls",  label: qsTr("TLS (cert)") }
                ]
                onChosen: function (v) {
                    const m = String(v);
                    page.eapMethod = m;
                    if (m === "peap" && page.eapPhase2 !== "mschapv2" && page.eapPhase2 !== "gtc" && page.eapPhase2 !== "md5")
                        page.eapPhase2 = "mschapv2";
                    else if (m === "ttls" && page.eapPhase2 !== "mschapv2" && page.eapPhase2 !== "pap" && page.eapPhase2 !== "gtc" && page.eapPhase2 !== "chap")
                        page.eapPhase2 = "mschapv2";
                    eapMethodChoice.value = Qt.binding(function () { return page.eapMethod; });
                }
            }
        }

        SetRow {
            visible: page.joinSecurity === "eap" && page.eapMethod !== "tls"
            icon: "gear"
            title: qsTr("Inner authentication")
            sub: qsTr("Phase 2 protocol inside the encrypted tunnel")
            SetChoice {
                id: eapPhase2Choice
                tone: page.tone
                value: page.eapPhase2
                options: page.eapMethod === "peap"
                    ? [ { value: "mschapv2", label: qsTr("MSCHAPv2") },
                        { value: "gtc",      label: qsTr("GTC") },
                        { value: "md5",      label: qsTr("MD5") } ]
                    : [ { value: "mschapv2", label: qsTr("MSCHAPv2") },
                        { value: "pap",      label: qsTr("PAP") },
                        { value: "gtc",      label: qsTr("GTC") },
                        { value: "chap",     label: qsTr("CHAP") } ]
                onChosen: function (v) {
                    page.eapPhase2 = String(v);
                    eapPhase2Choice.value = Qt.binding(function () { return page.eapPhase2; });
                }
            }
        }

        SetRow {
            visible: page.joinSecurity === "eap"
            icon: "user"
            title: qsTr("Username (identity)")
            sub: qsTr("Your account name, for example user@example.edu")
            SetField {
                id: eapIdentityField
                width: 280
                placeholder: qsTr("Username or email")
                text: page.eapIdentity
                onEdited: function (t) { page.eapIdentity = t; }
            }
        }

        SetRow {
            visible: page.joinSecurity === "eap" && page.eapMethod !== "tls"
            icon: "user"
            title: qsTr("Anonymous identity")
            sub: qsTr("Optional · sent outside the encrypted tunnel, for example anonymous@example.edu")
            SetField {
                width: 280
                placeholder: qsTr("Optional")
                text: page.eapAnonIdentity
                onEdited: function (t) { page.eapAnonIdentity = t; }
            }
        }

        SetRow {
            visible: page.joinSecurity === "psk" || (page.joinSecurity === "eap" && page.eapMethod !== "tls")
            icon: "key"
            title: qsTr("Password")
            SetField {
                id: pw
                width: 280
                text: page.joinPass
                onEdited: function (t) { page.joinPass = t; }
                Component.onCompleted: inputItem.echoMode = TextInput.Password
            }
        }

        SetRow {
            visible: page.joinSecurity === "eap" && page.eapMethod === "tls"
            icon: "file"
            title: qsTr("Client certificate")
            sub: /\.(p12|pfx)$/i.test(page.eapPrivateKey.trim())
                 ? qsTr("Optional when the private key is a .p12 or .pfx bundle")
                 : qsTr("Your client certificate file (.pem, .crt or .der)")
            RowLayout {
                spacing: Theme.s3
                SetField {
                    Layout.fillWidth: false
                    Layout.preferredWidth: 210
                    placeholder: qsTr("Path to certificate")
                    text: page.eapClientCert
                    onEdited: function (t) { page.eapClientCert = t; }
                }
                SetButton {
                    text: qsTr("Browse…")
                    tone: page.tone
                    busy: picker.running && page.pickTarget === "eap-client"
                    onClicked: page.pickCert("eap-client")
                }
            }
        }

        SetRow {
            visible: page.joinSecurity === "eap" && page.eapMethod === "tls"
            icon: "key"
            title: qsTr("Private key")
            sub: qsTr("Your private key file (.key, .pem or .p12)")
            RowLayout {
                spacing: Theme.s3
                SetField {
                    Layout.fillWidth: false
                    Layout.preferredWidth: 210
                    placeholder: qsTr("Path to private key")
                    text: page.eapPrivateKey
                    onEdited: function (t) { page.eapPrivateKey = t; }
                }
                SetButton {
                    text: qsTr("Browse…")
                    tone: page.tone
                    busy: picker.running && page.pickTarget === "eap-key"
                    onClicked: page.pickCert("eap-key")
                }
            }
        }

        SetRow {
            visible: page.joinSecurity === "eap" && page.eapMethod === "tls"
            icon: "key"
            title: qsTr("Private key password")
            sub: qsTr("Optional · leave blank if your key file is not encrypted")
            SetField {
                id: eapKeyPw
                width: 280
                placeholder: qsTr("Optional")
                text: page.eapKeyPass
                onEdited: function (t) { page.eapKeyPass = t; }
                Component.onCompleted: inputItem.echoMode = TextInput.Password
            }
        }

        SetRow {
            visible: page.joinSecurity === "eap"
            icon: "shield"
            title: qsTr("CA certificate")
            sub: page.eapCaCert.trim() !== ""
                 ? qsTr("Verifies the server with this certificate")
                 : page.eapNoVerifyCa
                   ? qsTr("Not set · server certificate verification is turned off")
                   : qsTr("Optional · leave empty to verify with system CA certificates")
            RowLayout {
                spacing: Theme.s3
                SetField {
                    Layout.fillWidth: false
                    Layout.preferredWidth: 210
                    placeholder: qsTr("System CA (default)")
                    text: page.eapCaCert
                    onEdited: function (t) { page.eapCaCert = t; }
                }
                SetButton {
                    text: qsTr("Browse…")
                    tone: page.tone
                    busy: picker.running && page.pickTarget === "eap-ca"
                    onClicked: page.pickCert("eap-ca")
                }
            }
        }

        SetRow {
            visible: page.joinSecurity === "eap" && (!page.eapNoVerifyCa || page.eapCaCert.trim() !== "")
            icon: "globe"
            title: qsTr("Server domain")
            sub: qsTr("Optional · checks the server certificate name, for example radius.example.edu")
            SetField {
                width: 280
                placeholder: qsTr("Optional")
                text: page.eapDomainMatch
                onEdited: function (t) { page.eapDomainMatch = t; }
            }
        }

        SetRow {
            visible: page.joinSecurity === "eap" && page.eapCaCert.trim() === ""
            icon: "shield"
            title: qsTr("Do not verify server certificate")
            sub: page.eapNoVerifyCa
                 ? qsTr("Warning · without verification, a rogue access point could capture credentials")
                 : qsTr("Off (recommended) · verifies the server against system CA certificates")
            chip: page.eapNoVerifyCa ? qsTr("Insecure") : ""
            chipTone: "warn"
            SetSwitch {
                checked: page.eapNoVerifyCa
                tone: page.tone
                onToggled: function (v) { page.eapNoVerifyCa = v; }
            }
        }

        // Connect, in its own row; the row says what is still missing rather than greying the button
        // with no reason (grammar 9c)
        SetRow {
            id: joinGo
            readonly property bool busyJoin: (Sys.wifiBusy && Sys.wifiBusyKind === "join") || hiddenJoin.running || eapJoin.running
            readonly property bool ready: page.joinMissing === "" && !Sys.wifiBusy && !hiddenJoin.running && !eapJoin.running
            icon: "check"
            title: qsTr("Connect")
            sub: page.joinMissing !== "" ? page.joinMissing
                 : qsTr("Joins %1 and remembers it").arg(page.joinTargetSsid)
            SetButton {
                visible: joinGo.ready || joinGo.busyJoin
                text: qsTr("Connect")
                tone: page.tone
                busy: joinGo.busyJoin
                onClicked: {
                    const ssid = page.joinTargetSsid;
                    if (page.joinSecurity === "eap") {
                        page.actSsid = ssid;
                        page.lastNote = "";
                        netActMark.request(true);
                        page._eapPayload = JSON.stringify({
                            ssid: ssid,
                            eap: page.eapMethod,
                            phase2: page.eapPhase2,
                            identity: page.eapIdentity.trim(),
                            anonymous_identity: page.eapAnonIdentity.trim(),
                            password: page.eapMethod === "tls" ? "" : page.joinPass,
                            ca_cert: page.eapCaCert.trim(),
                            verify_ca: !page.eapNoVerifyCa,
                            domain_suffix_match: page.eapDomainMatch.trim(),
                            client_cert: page.eapClientCert.trim(),
                            private_key: page.eapPrivateKey.trim(),
                            private_key_password: page.eapMethod === "tls" ? page.eapKeyPass : "",
                            hidden: page.joinHidden,
                            ifname: page.wifiIf
                        });
                        eapJoin.stdinEnabled = true;
                        eapJoin.running = true;
                        return;
                    }
                    if (page.joinHidden) {
                        page.actSsid = ssid;
                        page.lastNote = "";
                        netActMark.request(true);
                        const usePass = page.joinSecurity === "psk" && page.joinPass.length > 0;
                        hiddenJoin.command = usePass
                            ? ["nmcli", "--ask", "--wait", "25", "device", "wifi", "connect", ssid, "hidden", "yes"]
                            : ["nmcli", "--wait", "25", "device", "wifi", "connect", ssid, "hidden", "yes"];
                        hiddenJoin.stdinEnabled = true;
                        hiddenJoin.running = true;
                        return;
                    }
                    page.actSsid = page.joinName;
                    page.lastNote = "";
                    netActMark.request(true);
                    Sys.wifiJoin(page.joinName, page.joinPass);
                }
            }
        }

        SetIceFace {
            visible: page.lastNote !== ""
            compact: true
            icon: "note"
            kicker: qsTr("NOTE")
            caption: page.lastNote
        }
    }

    SetCard {
        heading: qsTr("Wired")
        tone: page.tone

        // Every Ethernet row is the approved WIRED row: the Ethernet port disc (with the red cross while
        // it is not connected), "Ethernet" and what is going on, the state as a chip. The two fallbacks
        // were faces: one titled "No wired interface" over the caption "Ethernet" (the wrong way
        // round) with the traffic-arrows disc.
        Repeater {
            model: page.ethDevs.length === 0 ? page.wiredDevs : []
            delegate: SetRow {
                id: wrow
                required property var modelData
                disc: wrow.modelData.connected ? "network-wired" : "network-wired-disconnected"
                title: qsTr("Ethernet")
                sub: {
                    var bits = [String(wrow.modelData.name || wrow.modelData.iface || "")];
                    if (wrow.modelData.connected && Sys.netKind !== "wifi" && Sys.netLinkMbps > 0)
                        bits.push(Sys.netLinkText);
                    return bits.filter(function (b) { return b !== ""; }).join(" · ");
                }
                chip: wrow.modelData.connected ? qsTr("Connected") : qsTr("Not connected")
                chipTone: wrow.modelData.connected ? "ok" : "dim"
            }
        }

        SetRow {
            visible: page.wiredDevs.length === 0 && page.ethDevs.length === 0 && !page.connsFail
            disc: "network-wired-disconnected"
            title: qsTr("Ethernet")
            sub: qsTr("No wired port was found on this computer")
            chip: qsTr("Not connected")
            chipTone: "dim"
        }

        // T-0242 fault 11: nmcli itself gave no device list — whether a wired port exists is unknown
        SetRow {
            visible: page.wiredDevs.length === 0 && page.ethDevs.length === 0 && page.connsFail
            disc: "network-wired-disconnected"
            title: qsTr("Ethernet")
            sub: qsTr("The network tool could not be read, so the wired ports are not known")
            chip: qsTr("Not known")
            chipTone: "dim"
        }

        Repeater {
            model: page.ethDevs
            delegate: SetRow {
                id: erow
                required property var modelData
                // the Ethernet port in both states, as approved: with the red cross while unplugged,
                // without it on a live link (it used to swap to the traffic arrows when connected)
                disc: erow.modelData.state === "connected" ? "network-wired" : "network-wired-disconnected"
                title: qsTr("Ethernet · %1").arg(String(erow.modelData.dev))
                sub: erow.modelData.state === "connected"
                     ? qsTr("Connected · %1").arg(String(erow.modelData.conn))
                     : (erow.modelData.state === "unavailable" ? qsTr("No cable plugged in")
                        : (erow.modelData.state === "unmanaged" ? qsTr("Not managed by the system")
                           : (erow.modelData.state === "disconnected" ? qsTr("Cable in, not connected")
                              : String(erow.modelData.state))))
                chip: erow.modelData.state === "connected" ? qsTr("Connected") : qsTr("Not connected")
                chipTone: erow.modelData.state === "connected" ? "ok" : "dim"
            }
        }
    }

    SetCard {
        heading: qsTr("VPN")
        tone: page.tone
        bare: true         // each saved VPN is a group of rows that draw their own cards
        note: qsTr("WireGuard and OpenVPN connections. Import the file your VPN provider gave you.")

        // The approved VPN section is ONE row: what there is, a count, and the way in. It opens to
        // the saved connections' own rows and the two import rows. (It was an empty-state card and
        // an "Import a VPN file" card carrying two buttons; the approved rows carry no buttons.)
        SetRow {
            disc: "network-vpn"
            title: qsTr("VPN")
            // T-0242 fault 9: "No VPN set up" is the list's answer — it is not said before vpnRead
            sub: page.vpnListFail ? qsTr("The VPN list could not be read")
                 : !page.vpnRead ? qsTr("Reading the VPN list…")
                 : !page.vpnTool ? qsTr("VPN needs the Nyxus VPN helper, which is not installed")
                 : page.vpnRows.length === 0 ? qsTr("No VPN set up")
                 : page.vpnRows.filter(function (v) { return v.on; }).length > 0 ? qsTr("Connected") : qsTr("Not connected")
            valueText: page.vpnListFail ? qsTr("Not read") : !page.vpnRead ? "" : page.vpnRows.length === 0 ? qsTr("None") : String(page.vpnRows.length)
            navigates: page.vpnTool
            onActivated: page.vpnOpen = !page.vpnOpen
        }

        // each saved VPN: ONE trailing control, the connect switch; a tap opens its Remove row under it
        // (Remove stood beside the switch, two controls on one row)
        Repeater {
            model: page.vpnRows
            delegate: ColumnLayout {
                id: vrow
                required property var modelData
                Layout.fillWidth: true
                spacing: Theme.s2
                SetRow {
                    disc: "network-vpn"
                    title: String(vrow.modelData.name)
                    sub: L.vpnSub({ kind: vrow.modelData.kind, endpoint: vrow.modelData.endpoint, autoconnect: vrow.modelData.kind === "wireguard" && vrow.modelData.autoconnect, route_all: vrow.modelData.route_all })
                         + " · " + (vrow.modelData.on ? qsTr("Connected") : qsTr("Not connected"))
                    navigates: true
                    chevron: false
                    onActivated: page.vpnEditName = page.vpnEditName === String(vrow.modelData.name) ? "" : String(vrow.modelData.name)
                    // connect / disconnect is a switch, like every other on / off on these pages
                    SetSwitch {
                        checked: !!vrow.modelData.on
                        pending: vpnAct.running && page.vpnBusyName === String(vrow.modelData.name)
                        enabled: !vpnAct.running
                        onToggled: {
                            page.vpnBusyName = String(vrow.modelData.name);
                            vpnAct.command = ["env", page.execPath, "nyxus-vpn",
                                              vrow.modelData.on ? "--down" : "--up", page.vpnBusyName];
                            vpnAct.running = true;
                        }
                    }
                }
                SetRow {
                    // T-0122: NetworkManager ignores autoconnect on a VPN profile (nm-settings), so only WireGuard can do this
                    visible: page.vpnEditName === String(vrow.modelData.name) && vrow.modelData.kind === "wireguard"
                    icon: "power"
                    title: qsTr("Connect at login")
                    sub: qsTr("Brings this VPN up by itself when you sign in")
                    SetSwitch {
                        checked: !!vrow.modelData.autoconnect
                        enabled: !vpnSet.running
                        tone: page.tone
                        onToggled: function (v) {
                            page.vpnBusyName = String(vrow.modelData.name);
                            vpnSet.command = ["python3", page.netIo, "vpn", "auto", page.vpnBusyName, v ? "yes" : "no"];
                            vpnSet.running = true;
                        }
                    }
                }
                SetRow {
                    visible: page.vpnEditName === String(vrow.modelData.name)
                    icon: "globe"
                    title: qsTr("Send all traffic through the VPN")
                    sub: vrow.modelData.route_all ? qsTr("Everything you do online goes through it") : qsTr("Only the VPN's own network goes through it; the rest uses your normal connection")
                    SetSwitch {
                        checked: !!vrow.modelData.route_all
                        enabled: !vpnSet.running
                        tone: page.tone
                        onToggled: function (v) {
                            page.vpnBusyName = String(vrow.modelData.name);
                            vpnSet.command = ["python3", page.netIo, "vpn", "route", page.vpnBusyName, v ? "all" : "only"];
                            vpnSet.running = true;
                        }
                    }
                }
                SetRow {
                    visible: page.vpnEditName === String(vrow.modelData.name) && page.vpnLogin.can
                    icon: "user"
                    title: qsTr("User name")
                    sub: qsTr("The name your VPN provider gave you, if it uses one")
                    NyxField { implicitWidth: 200; text: page.vpnUser; placeholder: qsTr("user name")
                               onEdited: function (t) { page.vpnUser = t; } }
                }
                SetRow {
                    visible: page.vpnEditName === String(vrow.modelData.name) && page.vpnLogin.can
                    icon: "key"
                    title: qsTr("Password")
                    sub: page.vpnPass !== "" ? qsTr("It is saved with this VPN")
                         : page.vpnLogin.saved ? qsTr("One is saved · type a new one to replace it")
                         : qsTr("Leave empty to be asked when it connects")
                    NyxField { implicitWidth: 200; text: page.vpnPass; secret: true
                               placeholder: page.vpnLogin.saved ? qsTr("saved") : qsTr("ask me")
                               onEdited: function (t) { page.vpnPass = t; } }
                }
                SetRow {
                    // shown once there is something to save (never a greyed button)
                    visible: page.vpnEditName === String(vrow.modelData.name) && page.vpnLogin.can
                             && (vpnLoginSet.running || page.vpnPass !== "" || (page.vpnUser !== page.vpnLogin.user && page.vpnUser !== ""))
                    icon: "check"
                    title: qsTr("Save sign-in")
                    sub: page.vpnPass === "" && page.vpnLogin.saved
                         ? qsTr("Saving without a password forgets the saved one: you are asked when it connects")
                         : qsTr("Used the next time this VPN connects")
                    SetButton {
                        text: qsTr("Save")
                        primary: true
                        tone: page.tone
                        busy: vpnLoginSet.running
                        onClicked: {
                            vpnLoginSet.text = page.vpnUser + "\n" + page.vpnPass + "\n";
                            page.vpnPass = "";
                            vpnLoginSet.command = ["env", page.execPath, "nyxus-vpn", "--login", String(vrow.modelData.name)];
                            vpnLoginSet.running = true;
                        }
                    }
                }
                SetRow {
                    visible: page.vpnEditName === String(vrow.modelData.name)
                    icon: "trash"
                    title: qsTr("Remove %1").arg(String(vrow.modelData.name))
                    sub: qsTr("Deletes this VPN connection · the file you imported is left in place")
                    SetButton {
                        text: qsTr("Remove")
                        danger: true
                        confirmText: qsTr("Click again to delete this VPN")
                        tone: page.tone
                        busy: vpnAct.running && page.vpnBusyName === String(vrow.modelData.name)
                        onClicked: {
                            page.vpnBusyName = String(vrow.modelData.name);
                            page.vpnEditName = "";
                            vpnAct.command = ["env", page.execPath, "nyxus-vpn", "--rm", page.vpnBusyName];
                            vpnAct.running = true;
                        }
                    }
                }
            }
        }

        SetRow {
            visible: page.tsInfo.installed === true
            icon: "globe"
            title: "Tailscale"
            sub: page.tsInfo.reading === true ? qsTr("Reading…") : page.tsInfo.failed === true ? qsTr("Could not be read just now") : page.tsInfo.running ? qsTr("Connected · %1 · %2 other devices").arg(String((page.tsInfo.ips || [""])[0])).arg(page.tsInfo.peers || 0)
                 : (page.tsInfo.error ? qsTr("Not connected · %1").arg(String(page.tsInfo.error)) : qsTr("Not connected"))
            SetSwitch {
                visible: page.tsInfo.failed !== true
                checked: page.tsInfo.running === true
                pending: tsProc.running
                enabled: !tsProc.running && page.tsInfo.reading !== true
                tone: page.tone
                onToggled: function (v) {
                    tsProc.command = ["python3", page.netIo, "vpn", "tailscale", v ? "up" : "down"];
                    tsProc.running = true;
                }
            }
        }
        SetRow {
            visible: page.vpnOpen && page.vpnTool
            icon: "dl"
            title: qsTr("Import a WireGuard file")
            sub: (picker.running && page.pickTarget === "vpn-wg") || (vpnImport.running && page.vpnKind === "wg")
                 ? qsTr("Choose the file in the Files window…")
                 : qsTr("The .conf file your provider gave you · the original is left in place")
            navigates: !picker.running && !vpnImport.running
            onActivated: page.pickFile("wg")
        }
        SetRow {
            visible: page.vpnOpen && page.vpnTool
            icon: "dl"
            title: qsTr("Import an OpenVPN file")
            sub: (picker.running && page.pickTarget === "vpn-ovpn") || (vpnImport.running && page.vpnKind === "ovpn")
                 ? qsTr("Choose the file in the Files window…")
                 : qsTr("The .ovpn file your provider gave you · the original is left in place")
            navigates: !picker.running && !vpnImport.running
            onActivated: page.pickFile("ovpn")
        }

        SetIceFace {
            visible: page.vpnNote !== ""
            compact: true
            kicker: qsTr("NOTE")
            caption: page.vpnNote
        }
    }

    SetCard {
        heading: qsTr("Airplane mode")
        tone: page.tone
        note: qsTr("Turns off every radio together: Wi-Fi, Bluetooth and mobile data. Turning it off brings back exactly the ones that were on before. You can still switch one radio back on while airplane mode is on.")

        SetRow {
            icon: "share"
            disc: "airplane-mode"    // the approved airplane disc (the old font code resolved to a share glyph)
            title: qsTr("Airplane mode")
            sub: NetWatch.apNote !== "" ? NetWatch.apNote
                 : NetWatch.airplaneSub + (NetWatch.airplaneOn || NetWatch.airplanePartial ? "" : " · " + L.airplaneDetail(NetWatch.apView))
            available: page.airAvailable
            unavailableReason: qsTr("This computer has no Wi-Fi, Bluetooth or mobile data")

            SetSwitch {
                checked: page.airplaneOn
                pending: NetWatch.apBusy
                enabled: page.airAvailable && !NetWatch.apBusy
                tone: page.tone
                onToggled: function (v) { NetWatch.airplaneSet(v); }
            }
        }

        Repeater {
            model: page.airAvailable ? Object.keys(NetWatch.apView.radios || ({})).sort() : []
            delegate: SetRow {
                id: rrow
                required property string modelData
                icon: modelData === "wifi" ? "wifi" : modelData === "bt" ? "bt" : "phone"
                title: L.radioWord(modelData)
                sub: (NetWatch.apView.hard_blocked || []).indexOf(modelData) >= 0 ? qsTr("Held off by a hardware switch or key")
                     : (NetWatch.apView.radios[modelData] ? qsTr("On") : qsTr("Off"))
                chip: NetWatch.apView.radios[modelData] ? qsTr("On") : qsTr("Off")
                chipTone: NetWatch.apView.radios[modelData] ? "ok" : "dim"
            }
        }

        SetRow {
            visible: NetWatch.airplaneOn && (NetWatch.apView.will_restore || []).length > 0
            icon: "refresh"
            title: qsTr("Coming back when you turn it off")
            sub: (NetWatch.apView.will_restore || []).map(L.radioWord).join(", ")
        }
    }

    SetCard {
        heading: qsTr("Sign-in pages")
        tone: page.tone
        note: qsTr("When a network wants a sign-in, you always get a notification. This also opens the page for you, once per network. Do Not Disturb holds it back.")

        SetRow {
            icon: "globe"
            title: qsTr("Open sign-in pages by themselves")
            sub: SettingsStore.boolValue("portal_autoopen", true) ? qsTr("On · a small window opens when a network asks for a sign-in")
                                                                  : qsTr("Off · use the notification or the Wi-Fi tile")
            SetSwitch { key: "portal_autoopen"; defaultValue: true; tone: page.tone }
        }
    }

    SetCard {
        heading: qsTr("Network sign-in check")
        tone: page.tone
        note: qsTr("Whether you can reach the internet comes from the system's own connection check.")
        visible: !page.portal

        SetIceFace {
            compact: true
            icon: "globe"      // reaching the internet, by any connection (it wore the Wi-Fi arcs on Ethernet)
            kicker: qsTr("CONNECTION CHECK")
            reading: page.connectivityState !== "" ? page.connectivityState : qsTr("Unknown")
            caption: page.connectivityCheck
                     ? qsTr("Internet checking is on")
                     : qsTr("Internet checking is off or not available")
            selected: page.connectivityState === "online"
        }
    }

    SetCard {
        heading: qsTr("Proxy")
        tone: page.tone
        note: qsTr("Sets the system proxy for apps you open from now on. Apps that are already running need a restart, and apps that ignore the system proxy need their own setting.")

        SetRow {
            icon: "globe"      // the way out to the internet (it took the funnel from the word "Mode")
            title: qsTr("Mode")
            // T-0242 fault 10: until a good read of `nyxus-proxy status`, the mode is not known —
            // the row says so and offers no choice standing on a value nobody read (it stood on
            // "Off" while the helper said manual)
            sub: page.proxyReadFail ? qsTr("The proxy helper could not be read, so the current mode is not known")
                 : !page.proxyGot ? qsTr("Reading the proxy settings…")
                 : qsTr("For offices and hotels that require a proxy")

            SetChoice {
                visible: page.proxyKnown
                tone: page.tone
                defaultValue: page.proxyMode
                options: [
                    { value: "none",   label: qsTr("Off") },
                    { value: "manual", label: qsTr("Manual") }
                ]
                onChosen: function (v) { page.proxyMode = String(v); }
            }
        }

        SetRow {
            title: qsTr("HTTP host")
            sub: qsTr("For example proxy.office.local")
            available: page.proxyKnown && page.proxyMode === "manual"
            unavailableReason: !page.proxyKnown ? qsTr("The proxy settings are not known yet")
                                                : qsTr("Set Mode to Manual first")

            // a framed field, as every other field on the page (it was a bare line of text with no well)
            NyxField { implicitWidth: 220; text: page.proxyHttpHost
                       onEdited: function (t) { page.proxyHttpHost = t; } }
        }

        SetRow {
            title: qsTr("HTTP port")
            sub: qsTr("Used for web traffic unless set otherwise")
            available: page.proxyKnown && page.proxyMode === "manual"
            unavailableReason: !page.proxyKnown ? qsTr("The proxy settings are not known yet")
                                                : qsTr("Set Mode to Manual first")

            // a framed field, as every other field on the page (it was a bare line of text with no well)
            NyxField { implicitWidth: 90; text: page.proxyHttpPort; numeric: true
                       onEdited: function (t) { page.proxyHttpPort = t; } }
        }

        SetRow {
            title: qsTr("HTTPS host")
            sub: qsTr("Leave blank to use the HTTP proxy")
            available: page.proxyKnown && page.proxyMode === "manual"
            unavailableReason: !page.proxyKnown ? qsTr("The proxy settings are not known yet")
                                                : qsTr("Set Mode to Manual first")

            // a framed field, as every other field on the page (it was a bare line of text with no well)
            NyxField { implicitWidth: 220; text: page.proxyHttpsHost
                       onEdited: function (t) { page.proxyHttpsHost = t; } }
        }

        SetRow {
            title: qsTr("HTTPS port")
            sub: qsTr("Leave blank to use the HTTP port")
            available: page.proxyKnown && page.proxyMode === "manual"
            unavailableReason: !page.proxyKnown ? qsTr("The proxy settings are not known yet")
                                                : qsTr("Set Mode to Manual first")

            // a framed field, as every other field on the page (it was a bare line of text with no well)
            NyxField { implicitWidth: 90; text: page.proxyHttpsPort; numeric: true
                       onEdited: function (t) { page.proxyHttpsPort = t; } }
        }

        SetRow {
            title: qsTr("Ignore hosts")
            sub: qsTr("Addresses that skip the proxy, separated by commas")
            available: page.proxyKnown && page.proxyMode === "manual"
            unavailableReason: !page.proxyKnown ? qsTr("The proxy settings are not known yet")
                                                : qsTr("Set Mode to Manual first")

            // a framed field, as every other field on the page (it was a bare line of text with no well)
            NyxField { implicitWidth: 220; text: page.proxyIgnore
                       onEdited: function (t) { page.proxyIgnore = t; } }
        }

        // the command on its own row, in the page's plain button (it stood loose under the card, filled).
        // Shown only when there is something to apply; the row says what is missing instead of greying.
        SetRow {
            id: proxyGo
            readonly property bool ready: page.proxyMode === "none"
                                          || (page.proxyHttpHost !== "" && page.proxyHttpPort !== "")
            // T-0242 fault 10: Apply is measured against what the system has, and with the read dead
            // or unread nothing is known to differ — no live Apply beside "nothing here is known"
            available: page.proxyKnown && (page.proxyDirty || proxyApply.running)
            icon: "check"
            title: qsTr("Apply")
            sub: !proxyGo.ready ? qsTr("Type the HTTP host and port first") : qsTr("Use these proxy settings from now on")
            SetButton {
                visible: proxyGo.ready || proxyApply.running
                text: qsTr("Apply proxy")
                tone: page.tone
                busy: proxyApply.running
                onClicked: page.applyProxy()
            }
        }

        SetIceFace {
            visible: page.proxyNote !== ""
            compact: true
            kicker: qsTr("NOTE")
            caption: page.proxyNote
            detail: page.proxyEnvFile
        }
    }

    SetCard {
        heading: qsTr("Known networks")
        tone: page.tone
        // only the saved networks that are not in range now (the others are rows above, once each)
        visible: Sys.hasWifi && page.savedAway.length > 0
        note: qsTr("Saved networks that are not in range now. Forget removes the saved password.")

        Repeater {
            model: page.savedAway
            delegate: SetRow {
                id: kn
                required property var modelData
                icon: "key"        // a remembered password
                title: String(kn.modelData.name)
                sub: qsTr("Saved · not in range now")
                SetButton {
                    text: qsTr("Forget")
                    danger: true
                    confirmText: qsTr("Forget %1").arg(String(kn.modelData.name))
                    tone: page.tone
                    busy: forgetter.running && page.forgetName === String(kn.modelData.name)
                    // a profile out of range is deleted by its own name (Sys.wifiForget resolves by SSID
                    // from the scan, which cannot see it)
                    onClicked: { page.forgetName = String(kn.modelData.name); forgetter.running = true; }
                }
            }
        }
    }

    SetCard {
        heading: qsTr("Connection details")
        tone: page.tone
        note: qsTr("Facts about the connection your internet goes through. Nothing can be changed here.")

        // No default route. Said in the same words as the rest of the page: when Wi-Fi is joined (the
        // WI-FI section says "Connected"), the joined network gives no internet, and that row says
        // "no internet" too; only with nothing joined is the computer simply offline. (It said
        // "Offline · no connection carries internet traffic" under a "Connected" Wi-Fi.)
        SetRow {
            visible: page.routeless
            disc: page.wifiJoined ? "network-wireless" : ""
            icon: "globe"
            title: qsTr("Internet")      // the subject; the chip says its state (as WIRED's Ethernet row)
            sub: page.wifiJoined
                 ? qsTr("Joined %1, but it has given this computer no route to the internet").arg(Sys.wifiName)
                 : qsTr("Nothing is connected, so no traffic reaches the internet")
            chip: page.wifiJoined ? qsTr("No internet") : qsTr("Offline")
            chipTone: page.wifiJoined ? "warn" : "dim"
        }

        SetRow {
            visible: !!page.det.dev
            icon: page.det.type === "ethernet" ? "net" : "wifi"
            // the glyph of the connection that carries the traffic (it was the Wi-Fi arcs on Ethernet too)
            disc: page.det.type === "ethernet" ? "network-wired" : "network-wireless"
            title: qsTr("Connection")
            sub: String(page.det.name || "") + " · " + String(page.det.dev || "")
            valueText: page.det.type === "wifi" ? qsTr("Wi-Fi")
                       : (page.det.type === "ethernet" ? qsTr("Ethernet") : String(page.det.type || ""))
        }
        SetRow {
            visible: !!page.det.dev
            icon: "globe"      // an address on the network (the traffic arrows are the section's own mark, and drawn larger)
            title: qsTr("IP address")
            sub: page.det.ip6 && page.det.ip6.length ? qsTr("IPv6 %1").arg(page.det.ip6[0]) : qsTr("No global IPv6 address")
            valueText: String(page.det.ip4 || qsTr("none"))
        }
        SetRow {
            visible: !!page.det.dev
            icon: "share"      // the node the traffic goes out through
            title: qsTr("Gateway")
            sub: qsTr("Where traffic leaves this network")
            valueText: String(page.det.gw || qsTr("none"))
        }
        SetRow {
            visible: !!page.det.dev
            icon: "globe"
            title: qsTr("DNS servers")
            sub: qsTr("They turn names into addresses")
            valueText: page.det.dns && page.det.dns.length ? page.det.dns.join(", ") : qsTr("none")
        }
        SetRow {
            visible: !!page.det.dev
            icon: "chip"
            title: qsTr("Hardware address (MAC)")
            sub: qsTr("Can differ for each network when address hiding is on")
            valueText: String(page.det.mac || qsTr("unknown"))
        }
        SetRow {
            visible: !!page.det.dev
            icon: "bolt"
            title: qsTr("Link speed")
            sub: page.det.type === "wifi"
                 ? (page.det.signal ? qsTr("Current transmit rate · signal %1").arg(page.det.signal)
                                    : qsTr("Current transmit rate"))
                 : qsTr("Negotiated with the switch or router")
            valueText: page.det.type === "wifi"
                       ? String(page.det.rate || page.det.cap || qsTr("unknown"))
                       : String(page.det.cap || qsTr("unknown"))
        }
        SetRow {
            visible: !!page.det.dev && page.det.type === "wifi"
            icon: "key"
            title: qsTr("Wi-Fi password")
            sub: page.pskNote !== "" ? page.pskNote
                 : (page.pskText !== "" && page.pskUuid === page.det.uuid
                    ? page.pskText : qsTr("Hidden · Show may ask for your password first"))
            SetButton {
                text: page.pskText !== "" && page.pskUuid === page.det.uuid ? qsTr("Hide") : qsTr("Show")
                icon: page.pskText !== "" && page.pskUuid === page.det.uuid ? "eye-off" : "eye"
                tone: page.tone
                busy: pskProc.running
                onClicked: {
                    if (page.pskText !== "" && page.pskUuid === page.det.uuid) {
                        page.pskText = "";
                        return;
                    }
                    page.pskUuid = String(page.det.uuid || "");
                    page.pskNote = "";
                    pskProc.command = ["nmcli", "-s", "-g", "802-11-wireless-security.psk",
                                       "connection", "show", page.pskUuid];
                    pskProc.running = true;
                }
            }
        }
    }

    SetCard {
        heading: qsTr("Connection settings")
        tone: page.tone
        // with no saved connection every row of it is hidden; the empty section still took the
        // page's section gap (a ~70 px blank under CONNECTION DETAILS)
        visible: page.connOptions.length > 0
        note: qsTr("IP address, DNS and metered use for one saved network. Nothing changes until you press Apply.")

        SetRow {
            icon: "gear"
            title: qsTr("Network to edit")
            sub: page.editConn ? (page.editActive ? qsTr("Connected now") : qsTr("Saved, not connected")) : ""
            available: page.connOptions.length > 0
            unavailableReason: qsTr("No saved Wi-Fi or Ethernet connections")
            SetChoice {
                id: drvEditUuid
                tone: page.tone
                value: page.editUuid
                options: page.connOptions
                onChosen: function (v) {
                    page.editUuid = String(v);
                    page.editNote = "";
                    page.readEdit();
                    // A pick assigns `value` inside SetChoice and cuts this
                    // binding; restore it so reloads still move the control.
                    drvEditUuid.value = Qt.binding(function () { return page.editUuid; });
                }
            }
        }

        SetRow {
            icon: "net"
            title: qsTr("IP settings")
            sub: page.ipMethod === "manual" ? qsTr("You type the address, gateway and DNS")
                                            : qsTr("The router gives out the address")
            available: page.editConn !== null
            unavailableReason: qsTr("Pick a network first")
            SetChoice {
                id: drvIpMethod
                tone: page.tone
                value: page.ipMethod
                options: [ { value: "auto", label: qsTr("Automatic") },
                           { value: "manual", label: qsTr("Manual") } ]
                onChosen: function (v) {
                    page.ipMethod = String(v);
                    // Restore the binding a pick cuts (see drvEditUuid).
                    drvIpMethod.value = Qt.binding(function () { return page.ipMethod; });
                }
            }
        }

        SetRow {
            visible: page.ipMethod === "manual"
            icon: "globe"
            title: qsTr("Address and prefix")
            sub: qsTr("Prefix 24 means 255.255.255.0")
            RowLayout {
                spacing: Theme.s4
                NyxField { implicitWidth: 150; text: page.ipAddr; placeholder: "192.168.1.50"; numeric: true
                           onEdited: function (t) { page.ipAddr = t; } }
                Text { renderType: Theme.textCrisp; text: "/"; color: Theme.swLabel; font.family: Theme.fNum; font.pixelSize: Theme.tLabel }
                NyxField { implicitWidth: 50; text: page.ipPrefix; placeholder: "24"; numeric: true
                           onEdited: function (t) { page.ipPrefix = t; } }
            }
        }

        SetRow {
            visible: page.ipMethod === "manual"
            icon: "net"
            title: qsTr("Gateway")
            sub: qsTr("Usually your router, for example 192.168.1.1")
            NyxField { implicitWidth: 150; text: page.ipGw; placeholder: "192.168.1.1"; numeric: true
                       onEdited: function (t) { page.ipGw = t; } }
        }

        SetRow {
            icon: "globe"
            title: qsTr("DNS servers")
            sub: page.ipMethod === "manual" ? qsTr("Comma-separated, for example 1.1.1.1, 9.9.9.9")
                                            : qsTr("Leave empty to use the router's DNS")
            available: page.editConn !== null
            unavailableReason: qsTr("Pick a network first")
            NyxField { implicitWidth: 220; text: page.ipDns; placeholder: qsTr("automatic"); numeric: true
                       onEdited: function (t) { page.ipDns = t; } }
        }

        SetRow {
            icon: "drop"
            title: qsTr("Metered connection")
            sub: qsTr("Yes asks apps to hold back big downloads")
            available: page.editConn !== null
            unavailableReason: qsTr("Pick a network first")
            SetChoice {
                id: drvMetered
                tone: page.tone
                value: page.metered
                options: [ { value: "unknown", label: qsTr("Automatic") },
                           { value: "yes", label: qsTr("Yes") },
                           { value: "no", label: qsTr("No") } ]
                onChosen: function (v) {
                    page.metered = String(v);
                    // A pick assigns `value` inside SetChoice and cuts this
                    // binding; restore it so Undo and reloads still move it.
                    drvMetered.value = Qt.binding(function () { return page.metered; });
                }
            }
        }

        // Apply and Undo, each on its own row and only once something was changed (they were two
        // buttons on one row, there before anything was edited); Apply is not offered while the row
        // says what is wrong with the fields
        SetRow {
            icon: "check"
            title: qsTr("Apply connection settings")
            sub: page.editProblem !== "" ? page.editProblem
                 : page.editFailed ? page.editNote
                 : (page.editActive ? qsTr("This network is in use · it drops for a few seconds, then reconnects")
                                    : qsTr("Saved now, used the next time this network connects"))
            available: page.editConn !== null && (page.editDirty || editWrite.running || editUp.running)
            unavailableReason: qsTr("Pick a network first")
            SetButton {
                visible: page.editValid || editWrite.running || editUp.running
                text: qsTr("Apply")
                danger: page.editActive
                confirmText: qsTr("Click again · the connection drops briefly")
                tone: page.tone
                busy: editWrite.running || editUp.running
                onClicked: page.applyEdit()
            }
        }
        SetRow {
            icon: "undo"
            title: qsTr("Undo edits")
            sub: qsTr("Puts back what NetworkManager has stored")
            available: page.editConn !== null && page.editDirty && !editWrite.running && !editUp.running
            SetButton {
                text: qsTr("Undo")
                tone: page.tone
                onClicked: page.loadEdit(page.editCur)
            }
        }

        SetIceFace {
            visible: page.editNote !== ""
            compact: true
            kicker: qsTr("NOTE")
            caption: page.editNote
            attention: editWrite.running || editUp.running
        }
    }

    SetCard {
        heading: qsTr("Mobile hotspot")
        tone: page.tone
        note: qsTr("Shares this computer's connection over Wi-Fi. Most Wi-Fi cards have one radio, so starting the hotspot disconnects you from your current Wi-Fi. Other devices only get internet if this computer is on Ethernet.")

        SetRow {
            id: hsRow
            icon: "wifi"
            title: qsTr("Hotspot")
            readonly property bool ready: page.hsSsid.trim() !== "" && (page.hsPass === "" || page.hsPass.length >= 8)
            sub: page.hotspotOn ? qsTr("On · other devices can join %1").arg(page.hsInfo.ssid || page.hsSsid || page.hotspotName)
                 : !ready ? qsTr("Off · give it a name, and a password of 8 characters or more (or none)")
                 : qsTr("Off")
            available: Sys.hasWifi && Sys.wifiOn
            unavailableReason: !Sys.hasWifi ? qsTr("No Wi-Fi adapter") : qsTr("Wi-Fi is off")
            SetButton {
                text: page.hotspotOn ? qsTr("Stop hotspot") : qsTr("Start hotspot")
                // Starting the hotspot takes the Wi-Fi radio, so it drops whatever Wi-Fi network is
                // joined, whether or not the internet goes through it: red label and a second click
                // whenever Wi-Fi is joined to a network (it warned only when Wi-Fi carried the traffic).
                danger: !page.hotspotOn && page.wifiJoined
                primary: !page.hotspotOn && !page.wifiJoined
                confirmText: qsTr("Click again · your Wi-Fi disconnects")
                tone: page.tone
                busy: hsStart.running || hsStop.running
                // not ready: no button (the row's caption says what is missing), never a greyed one
                visible: page.hotspotOn || hsStart.running || hsStop.running || hsRow.ready
                onClicked: {
                    if (page.hotspotOn) {
                        hsStop.running = true;
                    } else {
                        page.hsNote = "";
                        hsStart.stdinEnabled = true;
                        hsStart.running = true;
                    }
                }
            }
        }

        SetRow {
            // (a page's `visible` replaces SetRow's own `visible: available`, so both are said here)
            visible: !page.hotspotOn && Sys.hasWifi && Sys.wifiOn
            available: Sys.hasWifi && Sys.wifiOn
            icon: "wifi"
            title: qsTr("Hotspot name")
            sub: qsTr("What other devices see in their Wi-Fi list")
            NyxField { implicitWidth: 200; text: page.hsSsid; placeholder: qsTr("network name")
                       onEdited: function (t) { page.hsSsid = t; } }
        }

        SetRow {
            visible: !page.hotspotOn && Sys.hasWifi && Sys.wifiOn
            available: Sys.hasWifi && Sys.wifiOn
            icon: "key"
            title: qsTr("Hotspot password")
            sub: page.hsPass !== "" && page.hsPass.length < 8 ? qsTr("At least 8 characters")
                 : qsTr("Leave empty and a strong one is made for you")
            NyxField { implicitWidth: 200; text: page.hsPass; placeholder: qsTr("optional"); secret: true
                       onEdited: function (t) { page.hsPass = t; } }
        }

        SetRow {
            visible: page.hotspotOn
            icon: "key"
            title: qsTr("Hotspot password")
            sub: page.pskNote !== "" && page.pskUuid === page.hotspotName ? page.pskNote
                 : (page.pskText !== "" && page.pskUuid === page.hotspotName ? page.pskText : qsTr("Hidden"))
            SetButton {
                text: page.pskText !== "" && page.pskUuid === page.hotspotName ? qsTr("Hide") : qsTr("Show")
                icon: page.pskText !== "" && page.pskUuid === page.hotspotName ? "eye-off" : "eye"
                tone: page.tone
                busy: pskProc.running
                onClicked: {
                    if (page.pskText !== "" && page.pskUuid === page.hotspotName) {
                        page.pskText = "";
                        return;
                    }
                    page.pskUuid = page.hotspotName;
                    page.pskNote = "";
                    pskProc.command = ["nmcli", "-s", "-g", "802-11-wireless-security.psk",
                                       "connection", "show", "id", page.hotspotName];
                    pskProc.running = true;
                }
            }
        }

        SetRow {
            visible: page.hsInfo.exists
            icon: "wifi"
            title: qsTr("Band")
            sub: page.hotspotOn ? qsTr("Takes effect the next time the hotspot starts") : qsTr("5 GHz is faster, 2.4 GHz reaches further and works with every device")
            SetChoice {
                tone: page.tone
                value: page.hsInfo.band === "a" ? "a" : page.hsInfo.band === "bg" ? "bg" : "auto"
                options: [{ value: "auto", label: qsTr("Auto") }, { value: "bg", label: "2.4 GHz" }, { value: "a", label: "5 GHz" }]
                onChosen: function (v) {
                    hsBandProc.command = ["python3", page.netIo, "hotspot", "band", String(v)];
                    hsBandProc.running = true;
                }
            }
        }

        SetRow {
            visible: page.hotspotOn
            icon: "phone"
            title: qsTr("Connected devices")
            sub: L.clientsText(page.hsInfo.count || 0)
            chip: String(page.hsInfo.count || 0)
            chipTone: (page.hsInfo.count || 0) > 0 ? "ok" : "dim"
        }

        Repeater {
            model: page.hotspotOn ? (page.hsInfo.clients || []) : []
            delegate: SetRow {
                id: crow
                required property var modelData
                icon: "phone"
                title: L.clientName(modelData)
                sub: [(modelData.ip && modelData.name) ? modelData.ip : "", L.clientName(modelData) !== modelData.mac ? modelData.mac : "",
                      (modelData.signal !== null && modelData.signal !== undefined) ? modelData.signal + " dBm" : ""].filter(function (x) { return x !== ""; }).join(" · ")
            }
        }

        SetRow {
            visible: page.hotspotOn
            icon: "phone"
            title: qsTr("Join by scanning")
            sub: page.hsQrNote !== "" ? page.hsQrNote : qsTr("Point a phone camera at the code and it joins, no typing")
            SetButton {
                text: page.hsQrOpen ? qsTr("Hide code") : qsTr("Show code")
                tone: page.tone
                busy: hsQrProc.running
                onClicked: {
                    if (page.hsQrOpen) { page.hsQrOpen = false; page.hsQrRows = []; return; }
                    page.hsQrOpen = true;
                    hsQrProc.running = true;
                }
            }
        }

        SetRow {
            visible: page.hotspotOn && page.hsQrOpen && page.hsQrRows.length > 0
            title: qsTr("Scan to join %1").arg(page.hsInfo.ssid || "")
            sub: qsTr("The code holds the password, so keep it to yourself. It hides again when you leave this page.")
            minH: 168
            NetQr { rows: page.hsQrRows; implicitWidth: 144; implicitHeight: 144 }
        }

        SetIceFace {
            visible: page.hsNote !== ""
            compact: true
            kicker: qsTr("NOTE")
            caption: page.hsNote
        }
    }

    SetCard {
        heading: qsTr("Also on this machine")
        tone: page.tone

        SetRow {
            title: qsTr("Firewall")
            sub: qsTr("Blocks unwanted connections · same switch as in Security")
            navigates: true
            onActivated: Bus.openSettings("firewall")
        }
        SetRow {
            title: qsTr("Bluetooth")
            sub: qsTr("Headphones, speakers, keyboards and other nearby devices")
            navigates: true
            onActivated: Bus.openSettings("bluetooth")
        }
        SetRow {
            title: qsTr("Sound")
            sub: qsTr("Choose where sound plays")
            navigates: true
            onActivated: Bus.openSettings("sound")
        }
        SetRow {
            title: qsTr("Display")
            sub: qsTr("Screens and Night light")
            navigates: true
            onActivated: Bus.openSettings("display")
        }
        SetRow {
            icon: "plug"       // as the USB page's own summary (the removable-media disc reads as a phone)
            title: qsTr("USB & removable")
            sub: qsTr("Open, eject and open automatically")
            navigates: true
            onActivated: Bus.openSettings("usb")
        }
        SetRow {
            title: qsTr("Printers & scanners")
            sub: qsTr("Add a printer and see what is waiting to print")
            navigates: true
            onActivated: Bus.openSettings("printers")
        }
    }

    SetResetRow {
        what: qsTr("Wi-Fi")
        keys: ["portal_autoopen"]
    }

    // A plain framed one-line field. Theme tokens only.
    component NyxField: RoseFace {
        plain: true; asField: true; hot: inp.activeFocus; edgeInk: inp.activeFocus ? Theme.ringInk : "transparent"
        id: fld
        property alias text: inp.text
        property string placeholder: ""
        property bool numeric: false
        property bool secret: false
        signal edited(string t)
        implicitWidth: 200
        implicitHeight: 30
        radius: Theme.r1
        color: Theme.mxBleed ? Theme.mbK0 : Theme.surface
        border.width: Theme.mxBleed ? (inp.activeFocus ? 1.5 : 0) : Theme.hair
        border.color: Theme.mxBleed ? Theme.mbW : inp.activeFocus ? Theme.litState[0] : Theme.seamInk
        TextInput {
            renderType: Theme.textCrisp
            id: inp
            anchors.fill: parent
            anchors.leftMargin: Theme.s4
            anchors.rightMargin: Theme.s4
            verticalAlignment: TextInput.AlignVCenter
            clip: true
            color: Theme.swText
            echoMode: fld.secret ? TextInput.Password : TextInput.Normal
            font.family: fld.numeric ? Theme.fNum : Theme.fUi
            font.pixelSize: Theme.tLabel
            selectByMouse: true
            onTextEdited: fld.edited(text)
        }
        Text {
            renderType: Theme.textCrisp
            anchors.fill: inp
            verticalAlignment: Text.AlignVCenter
            visible: inp.text === "" && !inp.activeFocus
            text: fld.placeholder
            color: Theme.swLabel
            font.family: Theme.fUi
            font.pixelSize: Theme.tLabel
        }
    }
}
