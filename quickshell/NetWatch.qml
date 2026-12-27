pragma Singleton
// NetWatch — what the network is doing that the person should know about, and the one switch for
// airplane mode (Q-034).
//
//  * CAPTIVE PORTAL. Hotel, airport and cafe Wi-Fi join fine and then carry nothing until you sign in
//    on a web page. `net-io.py portal stream` follows NetworkManager's own Connectivity signal (no
//    polling). Behind a portal: one toast "Sign in to <network>" with a Sign in button, the flyout
//    Wi-Fi tile says "Sign in", Settings > Network shows a card, and the sign-in page opens by
//    itself in a clean browser window (its own profile: no cookies, no extensions) once per
//    episode, unless Do Not Disturb is on or Settings > Network > Open sign-in pages by themselves
//    is off. Signing in clears everything; the next portal is announced again.
//  * AIRPLANE MODE. One state for Wi-Fi, Bluetooth and mobile data; turning it off brings back
//    exactly the radios that were on. The flyout tile and the Settings switch both call this.
//
// Everything real happens in net-io.py (found through PATH, so the fence and the tests can stand in).
import Quickshell
import Quickshell.Io
import QtQuick
import "NetLogic.js" as L

Singleton {
    id: nw

    readonly property string io: String(Qt.resolvedUrl("net-io.py")).replace(/^file:\/\//, "")
    property bool started: false
    function start() { nw.started = true; nw.apRefresh(); }

    // ── captive portal ──
    property bool portal: false
    property string portalSsid: ""
    property string portalUri: ""
    property string portalState: ""
    property string portalKey: ""
    property string portalNote: ""
    property string portalError: ""
    property string portalTitle: ""        // its toast, taken back once you are signed in
    property int portalOpens: 0
    readonly property bool portalBusy: portalOpenProc.running
    readonly property bool autoOpen: SettingsStore.boolValue("portal_autoopen", true)

    function _snap(line) {
        var d = null;
        try { d = JSON.parse(String(line)); } catch (e) { return; }
        if (!d || typeof d !== "object") return;
        nw.portalError = String(d.error || "");
        if (d.error) return;
        nw.portalState = String(d.state || "");
        nw.portalSsid = L.plain(d.ssid || "");          // the network names itself: shown, never as markup
        nw.portalUri = String(d.uri || "");
        nw.portal = !!d.portal;
        var step = L.portalStep(nw.portalKey, d);
        nw.portalKey = step.key;
        if (step.cleared) { nw.portalNote = ""; if (nw.portalTitle !== "") Bus.toastWithdraw(nw.portalTitle); nw.portalTitle = ""; }
        if (!step.fresh) return;
        nw.portalTitle = L.portalSummary(d);
        Bus.announceWith(L.portalSummary(d), L.portalBody(), "Network", "notification",
                         [{ text: qsTr("Sign in"), invoke: function () { nw.portalOpen(); } }], true, false);
        if (nw.autoOpen && !Sys.holdToasts) nw.portalOpen();
    }
    function portalOpen() {
        if (portalOpenProc.running) return;
        nw.portalNote = "";
        portalOpenProc.command = nw.portalUri !== "" ? ["python3", nw.io, "portal", "open", nw.portalUri] : ["python3", nw.io, "portal", "open"];
        portalOpenProc.running = true;
    }
    Process {
        id: portalOpenProc
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                var d = {};
                try { d = JSON.parse(String(this.text || "{}")); } catch (e) { d = { ok: false, error: qsTr("The sign-in helper did not answer.") }; }
                nw.portalOpens += d.ok ? 1 : 0;
                nw.portalNote = d.ok ? qsTr("The sign-in page is open in its own window.") : String(d.error || qsTr("The sign-in page could not be opened."));
                if (!d.ok) Sys.announce(qsTr("Couldn't open the sign-in page"), nw.portalNote, "Network", "notification", true);
            }
        }
    }
    // setpriv --pdeathsig (the Q-043 rule): the kernel ends the stream the moment the shell dies, and
    // stdin is the shell's pipe, so the stream also ends on EOF. Either way it takes its portal-owner
    // marker back and the system's own captive-portal notice works again after a shell crash.
    Process {
        id: portalStream
        running: nw.started
        stdinEnabled: true
        command: ["setpriv", "--pdeathsig", "TERM", "python3", nw.io, "portal", "stream"]
        stdout: SplitParser { onRead: function (line) { nw._snap(line); } }
        onExited: if (nw.started) portalRetry.restart()
    }
    // the stream ends when NetworkManager is not there (a VM, a tty): try again, slowly
    Timer { id: portalRetry; interval: 60000; onTriggered: { portalStream.running = false; portalStream.running = true; } }

    // ── the internet is gone, though the network is still joined (T-0162) ──
    // The same stream says it. Not before it has lasted 45 s (roaming and waking up look the same for a moment), and
    // not again within ten minutes of the last card. Taken back when the internet, or the network itself, changes.
    readonly property bool joined: Sys.wifiConnected || LinkWatch.wiredUp
    readonly property bool offline: nw.started && nw.joined && (nw.portalState === "limited" || nw.portalState === "none")
    property bool lostShown: false
    property real lostAt: 0
    readonly property string lostTitle: qsTr("No internet")
    onOfflineChanged: {
        lostWait.stop();
        if (nw.offline) {
            lostWait.interval = Math.max(45000, Math.min(600000, nw.lostAt + 600000 - Date.now()));
            lostWait.start();
        } else if (nw.lostShown) {
            nw.lostShown = false;
            Bus.toastWithdraw(nw.lostTitle);
        }
    }
    Timer { id: lostWait; onTriggered: { pathProc.running = false; pathProc.running = true; } }
    // where the way ends (Wi-Fi, router or beyond it): asked once, for the card's words only
    Process {
        id: pathProc
        command: ["timeout", "20", "python3", nw.io, "path"]
        stdout: StdioCollector {
            onStreamFinished: {
                var d = {};
                try { d = JSON.parse(String(this.text || "{}")); } catch (e) { }
                if (nw.offline) nw._lost(d.ok && d.at_fault !== "" && d.text ? String(d.text) : "");
            }
        }
    }
    function _lost(why) {
        nw.lostShown = true;
        nw.lostAt = Date.now();
        var where = Sys.wifiConnected && Sys.wifiName ? qsTr("You are still joined to %1.").arg(L.plain(Sys.wifiName)) : qsTr("You are still connected to the network.");
        Bus.announceWith(nw.lostTitle, where + " " + (why || qsTr("If it does not come back, turn the router off and on.")), "Network", "network-connectivity-lost",
                         [{ text: qsTr("Open Network"), invoke: function () { Bus.openSettings("network"); } }], false, false);
    }

    // ── airplane mode ──
    property var apView: ({ mode: "unknown", radios: ({}), hard_blocked: [] })
    property bool apBusy: false
    property string apNote: ""
    readonly property bool airplaneOn: nw.apView.mode === "on"
    readonly property bool airplanePartial: nw.apView.mode === "partial"
    readonly property bool airplaneAvailable: nw.apView.mode !== "none" && nw.apView.mode !== "unknown"
    readonly property string airplaneSub: L.airplaneSub(nw.apView, nw.apBusy)
    readonly property string btArg: Sys.btAdapter ? (Sys.btOn ? "on" : "off") : "none"

    function apRefresh() {
        if (apStatus.running) return;
        apStatus.command = ["python3", nw.io, "airplane", "status", "--bt", nw.btArg];
        apStatus.running = true;
    }
    function airplaneSet(on) {
        if (nw.apBusy) return;
        nw.apBusy = true;
        nw.apNote = "";
        apSet.command = ["python3", nw.io, "airplane", "set", on ? "on" : "off", "--bt", nw.btArg];
        apSet.running = true;
    }
    function airplaneToggle() { nw.airplaneSet(!nw.airplaneOn); }
    Process {
        id: apStatus
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                try { var d = JSON.parse(String(this.text || "{}")); if (d.mode) nw.apView = d; } catch (e) { }
            }
        }
    }
    Process {
        id: apSet
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                nw.apBusy = false;
                var d = null;
                try { d = JSON.parse(String(this.text || "{}")); } catch (e) { d = null; }
                if (!d) { nw.apNote = qsTr("The radio helper did not answer."); return; }
                if (d.mode) nw.apView = d;
                // Bluetooth is the shell's own (BlueZ adapter): the helper says what it should be
                if (d.bt_target !== undefined && d.bt_target !== null && Sys.btAdapter) Sys.btAdapter.enabled = d.bt_target;
                if (!d.ok) {
                    nw.apNote = String(d.error || qsTr("The radio change was refused."));
                    Sys.announce(qsTr("Airplane mode did not change"), nw.apNote, "Nyxus", "notification", true);
                }
            }
        }
    }
    // radios changed behind our back (a key, Settings, another app): read the state again, once, later
    Timer { id: apSettle; interval: 1200; onTriggered: nw.apRefresh() }
    Connections {
        target: Sys
        function onWifiOnChanged() { if (nw.started && !nw.apBusy) apSettle.restart(); }
        function onBtOnChanged() { if (nw.started && !nw.apBusy) apSettle.restart(); }
    }

    IpcHandler {
        target: "net"
        function state(): string {
            return JSON.stringify({ portal: nw.portal, ssid: nw.portalSsid, key: nw.portalKey, opens: nw.portalOpens, note: nw.portalNote, internet: nw.portalState, lost: nw.lostShown,
                                    airplane: nw.apView.mode, radios: nw.apView.radios, busy: nw.apBusy, apNote: nw.apNote });
        }
        function portalOpen(): string { nw.portalOpen(); return "opening"; }
        function airplane(on: string): string { nw.airplaneSet(on === "on"); return "asked"; }
        function refresh(): string { nw.apRefresh(); return "refreshing"; }
    }
}
