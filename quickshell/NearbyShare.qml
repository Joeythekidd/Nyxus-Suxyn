pragma Singleton
// NearbyShare — send and receive files and links with phones and other computers on the same network
// (Q-034). It speaks the open LocalSend protocol, so the LocalSend app on an iPhone, an Android phone or
// another computer shows up here and this computer shows up there. The work is nearby-io.py; this
// file is the shell side: the switch, the device list, the Accept / Decline prompt, progress cards.
//
// SAFE BY DEFAULT: the daemon only exists while Settings > Sharing > Nearby Share is ON (default OFF),
// nothing is written until you press Accept (no answer in 60 seconds is a Decline), files land in one
// folder and never overwrite anything. EVERY offer asks, from every device: LocalSend can not prove who
// is sending, so "trusted" is a label the prompt shows (marked unverified), never an auto-accept.
// Sending: over https the other device's certificate is pinned before anything leaves; a device that
// only speaks plain http is marked "unencrypted" in the Share menu and a send to it asks first.
import Quickshell
import Quickshell.Io
import QtQuick
import "NetLogic.js" as L

Singleton {
    id: ns

    readonly property string io: String(Quickshell.env("NYXUS_NEARBY_IO") || "") !== "" ? String(Quickshell.env("NYXUS_NEARBY_IO")) : String(Qt.resolvedUrl("nearby-io.py")).replace(/^file:\/\//, "")
    readonly property bool enabled: SettingsStore.boolValue("nearby_enabled", false)
    readonly property string alias: String(SettingsStore.value("nearby_name", "") || "")
    readonly property string folder: String(SettingsStore.value("nearby_dir", "") || "") !== ""
        ? String(SettingsStore.value("nearby_dir", "")) : (Quickshell.env("HOME") + "/Downloads/Nearby")
    readonly property var trusted: SettingsStore.value("nearby_trusted", [])
    // Q-034c: the name each trusted device had when it was marked (a new key, default {}), so the Share
    // menu can flag ANOTHER device that uses a trusted device's name, even while the real one is away
    readonly property var trustedNames: SettingsStore.value("nearby_trusted_names", ({}))
    readonly property var trustCtx: ({ fps: ns.trusted, names: ns.trustedNames })
    readonly property int menuMax: 8          // device rows in the Share menu; the rest are in Settings
    property bool started: false
    function start() { ns.started = true; }

    property bool ready: false
    property string myName: ""
    property string error: ""
    property var devices: []
    property string _devJson: "[]"
    property var pending: null            // the offer waiting for Accept / Decline
    property string pendingTitle: ""      // its toast, withdrawn when the offer is answered or gives up
    function _clearPending() { if (ns.pendingTitle !== "") Bus.toastWithdraw(ns.pendingTitle); ns.pendingTitle = ""; ns.pending = null; }
    property var transfers: ({})          // id -> { dir, name, done, total }
    property var cards: ({})              // ids that have a progress card on screen
    function _closeCard(k) {
        var c = ns.cards;
        if (!c[k]) return;
        delete c[k];
        ns.cards = c;
        Bus.toastProgress("nearby:" + k, "", "", -3, null);   // leaves; the result has its own toast
    }
    function _closeCards() { for (var k in ns.cards) ns._closeCard(k); }
    property string note: ""
    property int received: 0
    readonly property bool visible_: ns.ready
    readonly property int deviceCount: ns.devices.length

    function setEnabled(on) { SettingsStore.setValue("nearby_enabled", !!on); }
    function setName(n) { SettingsStore.setValue("nearby_name", String(n || "").trim()); }
    function setFolder(p) { SettingsStore.setValue("nearby_dir", String(p || "").trim()); }
    function isTrusted(fp) { return ns.trusted.indexOf(fp) >= 0; }
    function trust(fp, on, name) {
        var t = ns.trusted.slice(), i = t.indexOf(fp);
        var d = ns.deviceByFp(fp);
        // a device that only speaks plain http can not be marked (it could never be sent anything, and
        // its name proves nothing); unmarking always works, listed or not
        if (on && (!d || String(d.protocol) === "http")) return false;
        if (on && i < 0) t.push(fp);
        if (!on && i >= 0) t.splice(i, 1);
        var nm = {}, old = ns.trustedNames || {};
        for (var k in old) if (t.indexOf(k) >= 0) nm[k] = old[k];
        if (on) nm[fp] = String(name !== undefined ? name : d.alias).slice(0, 60);
        SettingsStore.setValues({ "nearby_trusted": t, "nearby_trusted_names": nm });
        ns._sendTrust(t);
        return true;
    }
    function _sendTrust(t) { ns._cmd({ cmd: "trust", fps: t }); }
    // a device marked before names were kept: its name is learned the first time it PROVES its certificate
    // (only the real device can), so look-alikes are flagged from then on
    function _learnTrustedNames() {
        var nm = null, old = ns.trustedNames || {};
        for (var i = 0; i < ns.devices.length; i++) {
            var d = ns.devices[i];
            if (d.verified && String(d.protocol) === "https" && ns.isTrusted(d.fingerprint) && !old[d.fingerprint]) {
                if (!nm) { nm = {}; for (var k in old) nm[k] = old[k]; }
                nm[d.fingerprint] = String(d.alias).slice(0, 60);
            }
        }
        if (nm) SettingsStore.setValue("nearby_trusted_names", nm);
    }

    // a new name or folder only takes hold in a fresh daemon: stop it, and bring it back a moment later
    property bool paused: false
    function restart() { if (daemon.running) { ns.paused = true; resumeTimer.restart(); } }
    Timer { id: resumeTimer; interval: 700; onTriggered: ns.paused = false }

    function _cmd(o) { if (daemon.running) daemon.write(JSON.stringify(o) + "\n"); }
    function scan() { ns.note = ""; ns._cmd({ cmd: "scan" }); }
    function addAddress(text) {
        var a = L.validAddress(text);
        if (!a) { ns.note = qsTr("That is not an address. Try 192.168.1.20 or 192.168.1.20:53317."); return false; }
        ns.note = qsTr("Looking for a device at %1…").arg(a.ip);
        ns._cmd({ cmd: "add", ip: a.ip, port: a.port });
        return true;
    }
    function accept(id) { ns._cmd({ cmd: "accept", id: id }); ns._clearPending(); }
    function decline(id) { ns._cmd({ cmd: "decline", id: id }); ns._clearPending(); }
    function cancel(id) { ns._cmd({ cmd: "cancel", id: id }); }
    function deviceByFp(fp) { for (var i = 0; i < ns.devices.length; i++) if (ns.devices[i].fingerprint === fp) return ns.devices[i]; return null; }
    // sends waiting for the person's yes to plain http (the daemon answered "confirm"): id -> command
    property var outbox: ({})
    property string confirmTitle: ""
    function _send(o) {
        var ob = ns.outbox; ob[o.id] = o; ns.outbox = ob;
        ns._cmd(o);
    }
    function _confirmSend(id, yes) {
        var ob = ns.outbox, o = ob[id];
        if (ns.confirmTitle !== "") Bus.toastWithdraw(ns.confirmTitle);
        ns.confirmTitle = "";
        if (!o) return;
        if (!yes || !o.token) { delete ob[id]; ns.outbox = ob; ns.note = qsTr("Not sent"); return; }
        // the yes counts for THIS send to the address the person was shown, once: the daemon's token is
        // bound to (send, device, ip, port); if the device moved meanwhile the daemon asks again
        var c = {}; for (var k in o) if (k !== "token") c[k] = o[k];
        c.plain_ok = true;
        c.confirm_token = o.token;
        delete o.token; ns.outbox = ob;          // the job stays (a "moved" question can come back for it)
        ns.note = qsTr("Sending…");
        ns._cmd(c);
    }
    function _done(id) { var ob = ns.outbox; if (ob[id]) { delete ob[id]; ns.outbox = ob; } }
    function sendFiles(fp, paths) {
        var d = ns.deviceByFp(fp);
        if (!d || !paths || paths.length === 0) return;
        ns.note = qsTr("Asking %1…").arg(d.alias);
        ns._send({ cmd: "send", id: "s" + Date.now(), to: fp, paths: paths });
    }
    function sendText(fp, text) {
        var d = ns.deviceByFp(fp);
        if (!d || String(text || "") === "") return;
        ns.note = qsTr("Asking %1…").arg(d.alias);
        ns._send({ cmd: "send", id: "s" + Date.now(), to: fp, text: String(text) });
    }

    // The right-click "Share" list. Off → the first row turns it on; nobody around → says so.
    function menuEntries(paths, text) {
        var rows = [];
        if (!ns.enabled) {
            rows.push({ label: qsTr("Turn on Nearby Share…"), icon: "share", action: function () { Bus.openSettings("sharing"); } });
            return rows;
        }
        if (!ns.ready) {
            rows.push({ label: qsTr("Nearby Share is starting…"), icon: "share", action: function () { ns.scan(); } });
            return rows;
        }
        var list = L.sortDevices(ns.devices), ctx = ns.trustCtx;
        if (list.length === 0) {
            rows.push({ label: qsTr("No devices found · look again"), icon: "refresh", action: function () { ns.scan(); } });
        }
        // marked devices first, then the rest; at most menuMax rows (a flood of fake devices can not
        // make a menu taller than the screen); the full, paged list is in Settings
        var marked = list.filter(function (d) { return L.trustKind(d, ctx) === "trusted"; });
        list = marked.concat(list.filter(function (d) { return L.trustKind(d, ctx) !== "trusted"; }));
        for (var i = 0; i < Math.min(list.length, ns.menuMax); i++) {
            (function (d) {
                // the warning comes FIRST after the name (a narrow menu elides the end), with a warning
                // icon: a copy of a trusted device's name, "unencrypted" (asks first) or "not verified".
                // A marked device says "trusted". The word is the row's own hint element, never part of the name (Q-034d D3)
                rows.push({ label: d.alias, hint: L.menuHint(d, ctx), icon: L.menuIcon(d, ctx),
                            action: function () { if (text !== undefined && text !== null) ns.sendText(d.fingerprint, text); else ns.sendFiles(d.fingerprint, paths); } });
            })(list[i]);
        }
        if (list.length > ns.menuMax)
            rows.push({ label: qsTr("%1 more devices · all of them in Settings…").arg(list.length - ns.menuMax), icon: "share",
                        action: function () { Bus.openSettings("sharing"); } });
        rows.push({ separator: true });
        rows.push({ label: qsTr("Nearby Share settings…"), icon: "gear", action: function () { Bus.openSettings("sharing"); } });
        return rows;
    }
    function openSendMenu(paths, text) { Menu.openAtPointer(ns.menuEntries(paths, text), null, qsTr("Send to a nearby device"), 0, 0); }

    function _event(line) {
        var e = null;
        try { e = JSON.parse(String(line)); } catch (x) { return; }
        if (!e || !e.event) return;
        e = L.cleanEvent(e);                 // names, file names and messages come from the network: plain text only
        var who = e.from ? String(e.from.alias || "") : "";
        switch (e.event) {
        case "ready":
            ns.ready = true; ns.error = ""; ns.myName = String(e.alias || "");
            ns._sendTrust(ns.trusted);
            break;
        case "devices":
            // the same list again (the reaper re-sends it) changes nothing: no new array, no rebinding
            var dj = JSON.stringify(e.devices || []);
            if (dj !== ns._devJson) { ns._devJson = dj; ns.devices = L.sortDevices(e.devices || []); ns._learnTrustedNames(); }
            if (ns.note.indexOf("Looking") === 0 || ns.note.indexOf("Asking") === 0) ns.note = "";
            break;
        case "incoming":
            ns._clearPending();
            ns.pending = e;                  // ALWAYS a question: there is no auto-accept (see the top)
            var sum = e.kind === "text" ? qsTr("%1 wants to send you a message").arg(who) : qsTr("%1 wants to send you %2").arg(who).arg(L.filesSummary(e.files));
            var body = L.offerOrigin(e.from, ns.trustCtx) + " · " + (e.kind === "text" ? String(e.text || "").slice(0, 160) : qsTr("Nearby Share · saved to %1").arg(ns.folder));
            ns.pendingTitle = sum;
            Bus.announceWith(sum, body, "Nearby Share", "notification",
                             [{ text: qsTr("Accept"), invoke: function () { ns.accept(e.id); } },
                              { text: qsTr("Decline"), invoke: function () { ns.decline(e.id); } }], true, false);
            break;
        case "progress":
            var t = ns.transfers, k = String(e.id);
            if (e.done >= e.total) {
                delete t[k];
                // a file finished: a card that is showing says 100 %; a fast transfer that never had a
                // card does not get one now (the result toast says it all)
                if (ns.cards[k]) Bus.toastProgress("nearby:" + k, e.dir === "in" ? qsTr("Receiving") : qsTr("Sending"), e.name, 1, function () { ns.cancel(k); });
            } else {
                t[k] = { dir: e.dir, name: e.name, done: e.done, total: e.total };
                var cs = ns.cards; cs[k] = true; ns.cards = cs;
                Bus.toastProgress("nearby:" + k, e.dir === "in" ? qsTr("Receiving") : qsTr("Sending"), e.name + " · " + L.bytesText(e.done) + " / " + L.bytesText(e.total),
                                  L.pct(e.done, e.total), function () { ns.cancel(k); });
            }
            ns.transfers = t;
            break;
        case "received":
            ns._clearPending(); ns._closeCard(String(e.id)); ns.received += e.count; ns.transfers = ({});
            var got = e.expected !== undefined && e.expected > e.count ? qsTr("%1 of %2 files").arg(e.count).arg(e.expected)
                    : e.count === 1 ? qsTr("1 file") : qsTr("%1 files").arg(e.count);
            Bus.announceWith(qsTr("Received %1 from %2").arg(got).arg(who), ns.folder, "Nearby Share", "complete",
                             [{ text: qsTr("Open folder"), invoke: function () { Quickshell.execDetached(["xdg-open", ns.folder]); } }], false, false);
            break;
        case "text":
            ns._clearPending();
            var txt = String(e.raw_text || ""), url = L.urlOf(txt), acts = [{ text: qsTr("Copy"), invoke: function () { Run.copy(txt, function () {}, function () {}); } }];
            if (url !== "") acts.push({ text: qsTr("Open"), invoke: function () { Quickshell.execDetached(["xdg-open", url]); } });
            Bus.announceWith(qsTr("%1 sent you a message").arg(who), String(e.text || "").slice(0, 200), "Nearby Share", "notification", acts, true, false);
            break;
        case "confirm":
            // a plain-http device: nothing has left yet. Ask, and only a yes sends (with plain_ok)
            var ob2 = ns.outbox, job = ob2[String(e.id)];
            if (!job || String(e.token || "") === "") break;
            job.token = String(e.token);             // the one-time token for exactly this address
            ns.outbox = ob2;
            ns.note = "";
            if (ns.confirmTitle !== "") Bus.toastWithdraw(ns.confirmTitle);
            var where = String(e.ip || "") + (e.reason === "moved" ? ":" + String(e.port || "") : "");
            var ct = e.reason === "moved" ? qsTr("%1 moved: nothing was sent").arg(String(e.to || ""))
                                          : qsTr("Send to %1 without encryption?").arg(String(e.to || ""));
            ns.confirmTitle = ct;
            Bus.announceWith(ct, e.reason === "moved"
                             ? qsTr("It now answers at %1, not where you said yes. Send there unencrypted? Anyone on this network could read it.").arg(where)
                             : qsTr("%1 (%2) only takes unencrypted transfers: anyone on this network could read it, and the device can't be verified.").arg(String(e.to || "")).arg(where),
                             "Nearby Share", "notification",
                             [{ text: qsTr("Send anyway"), invoke: function () { ns._confirmSend(String(e.id), true); } },
                              { text: qsTr("Cancel"), invoke: function () { ns._confirmSend(String(e.id), false); } }], true, false);
            break;
        case "sent":
            ns._done(String(e.id));
            ns.note = ""; ns.transfers = ({}); ns._closeCard(String(e.id));
            Sys.announce(qsTr("Sent"), qsTr("%1 received it").arg(String(e.to || "")), "Nearby Share", "complete", false);
            break;
        case "declined":
            ns._done(String(e.id));
            ns._clearPending(); ns._closeCard(String(e.id)); ns.note = e.to ? qsTr("%1 declined").arg(String(e.to)) : "";
            if (e.to) Sys.announce(qsTr("Declined"), qsTr("%1 did not accept it").arg(String(e.to)), "Nearby Share", "notification", false);
            break;
        case "cancelled":
            ns._clearPending(); ns._closeCard(String(e.id)); ns.transfers = ({}); ns.note = qsTr("Cancelled");
            if (e.reason === "idle" || e.reason === "sender" || e.reason === "broken") {
                ns.note = e.count > 0 ? qsTr("The transfer stopped · %1 of %2 files arrived").arg(e.count).arg(e.expected || e.count)
                                      : qsTr("The transfer stopped before anything arrived");
                Sys.announce(qsTr("Nearby Share"), ns.note, "Nearby Share", "notification", false);
            }
            break;
        case "failed":
            ns._done(String(e.id));
            ns._closeCard(String(e.id));
            ns.note = String(e.error || "");
            Sys.announce(qsTr("Nearby Share"), ns.note, "Nearby Share", "notification", true);
            break;
        case "error":
            ns.error = String(e.error || "");
            break;
        }
    }

    Process {
        id: daemon
        running: ns.started && ns.enabled && !ns.paused
        stdinEnabled: true
        command: {
            // setpriv --pdeathsig (the Q-043 rule): the listener dies with the shell, never orphaned
            var c = ["setpriv", "--pdeathsig", "TERM", "python3", ns.io, "daemon", "--dir", ns.folder];
            if (ns.alias !== "") c = c.concat(["--alias", ns.alias]);
            var extra = String(Quickshell.env("NYXUS_NEARBY_EXTRA") || "");     // the fence / tests: --http --no-multicast --port N
            if (extra !== "") c = c.concat(extra.split(" ").filter(function (x) { return x !== ""; }));
            return c;
        }
        stdout: SplitParser { onRead: function (line) { ns._event(line); } }
        onRunningChanged: if (!running) { ns.ready = false; ns.devices = []; ns._devJson = "[]"; ns._clearPending(); ns._closeCards(); ns.transfers = ({}); }
    }

    IpcHandler {
        target: "nearby"
        function state(): string { return JSON.stringify({ enabled: ns.enabled, ready: ns.ready, error: ns.error, devices: ns.devices, pending: ns.pending ? ns.pending.id : "", note: ns.note, received: ns.received }); }
        function enable(on: string): string { ns.setEnabled(on === "on"); return on; }
        function scan(): string { ns.scan(); return "scanning"; }
        function add(addr: string): string { return ns.addAddress(addr) ? "adding" : "bad address"; }
        function sendText(fp: string, text: string): string { ns.sendText(fp, text); return "sent"; }
        function accept(): string { if (!ns.pending) return "none"; ns.accept(ns.pending.id); return "accepted"; }
        function decline(): string { if (!ns.pending) return "none"; ns.decline(ns.pending.id); return "declined"; }
        function menu(): string { ns.openSendMenu([], null); return "menu"; }
        function confirmSend(yes: string): string { for (var k in ns.outbox) if (ns.outbox[k].token) { ns._confirmSend(k, yes === "yes"); return "answered"; } return "none"; }
        function trust(fp: string, on: string): string { return ns.trust(fp, on === "on") ? "ok" : "refused"; }
    }
}
