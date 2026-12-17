pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ Privacy & Security ▸ Firewall.
// Status from nyxus-secure; toggle via pkexec apply. Same engine as HEMERA
// and the wizard. No terminal, no GTK dump.
//
// TRK-4300 (item 18) · ALLOWED SERVICES AND PORTS. nyxus-secure only turns
// the whole firewall on or off; opening one port used to need a terminal.
// The rules card reads firewalld directly (read-only `firewall-cmd` queries
// need no password) and writes through ONE `pkexec
// /usr/local/libexec/nyxus-firewall-helper <verb> <zone> <item>`: the helper
// validates the zone, the service or the port, runs `firewall-cmd --permanent
// --zone=… --add-service=…` (or remove / port) and then `--reload` itself.
// Ship audit M-13: com.nyxus.firewall.* names only that helper, one action per
// verb, auth_admin, so one password is one change; it used to name
// /usr/bin/firewall-cmd at auth_admin_keep (any firewall change for 5 minutes).
// Every pkexec is bounded by `timeout -k 5 60` (HardwareCaps.qml ruling,
// 2026-11-18): an unanswered prompt gives up after a minute with exit 124.
// After every write the lists are read back from firewalld, never assumed.
// Lists are read from the zone XML file, not from firewall-cmd: here every
// zone-settings query needs a password under firewalld's polkit policy, and
// a page load must never prompt (see readLists()).
// ufw and bare nft are NOT driven from here — this machine runs firewalld;
// on any other backend the card says so instead of pretending.
//
// sec-clean-listeners (Q-032, 2026-12-04) · LISTENING ON THIS COMPUTER. Every
// program that waits for connections, put together with what the firewall lets
// in on each network it is on, from `nyxus-listeners-check --json` (read-only:
// sockets + the zone XML files, no password). Each row says WHO can reach it:
// this computer only / your own devices (Tailscale) / this network / blocked,
// and whether it is expected. "Too open" and "unexpected" are the findings.
import Quickshell
import Quickshell.Io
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
    // Privileged calls: a root-owned-only PATH (never the caller's ~/.local/bin). S-1.
    readonly property string rootPath: "PATH=/usr/local/sbin:/usr/local/bin:/usr/bin"
    title: qsTr("Firewall")
    blurb: qsTr("Keeps unwanted connections from outside away from this computer.")

    property string fw: "off"
    property string lastNote: ""
    property string applySpec: ""

    // ── rules state (all read from firewalld) ───────────────────────────
    property bool probed: false
    property bool hasFirewallCmd: false
    property string backend: ""          // "firewalld" | "ufw" | "" (none running)
    property string defaultZone: ""
    property string routeDev: ""
    property var zones: []               // [{ name, ifaces }]
    property string zone: ""
    property string zoneFile: ""
    property string zoneTarget: ""       // "ACCEPT" = trusted: everything is let in
    property var services: []            // saved config of `zone` (zone XML)
    property var ports: []
    property bool listsRead: false
    property var allServices: []
    property string svcFilter: ""
    property string svcPick: ""
    property string portNum: ""
    property string portProto: "tcp"
    property string ruleNote: ""
    property string pendingWhat: ""      // human label of the change in flight
    property bool ruleOk: true
    function plural(n, one, many) { return Number(n) === 1 ? one : many.arg(n); }

    readonly property bool firewalldLive: page.backend === "firewalld" && page.hasFirewallCmd

    function reload() { st.running = true; }
    // Re-read when the Settings window is shown again, so nothing here is
    // a stale answer from before the setting changed elsewhere.
    onReshown: {
        page.reload();
        backendProbe.running = true;
        listenProc.running = true;
    }

    Component.onCompleted: {
        page.reload();
        backendProbe.running = true;
        listenProc.running = true;
    }

    // ── listening programs (nyxus-listeners-check) ──────────────────────
    property var listen: ({})
    property bool listenRead: false
    property string listenError: ""
    property bool showLocal: false
    readonly property var listenRows: {
        var all = (page.listen && page.listen.listeners) || [];
        return all.filter(function (r) { return page.showLocal || r.verdict !== "local"; })
                  .sort(function (a, b) {
                      function rank(r) { return r.verdict === "unexpected" ? 0 : r.verdict === "too-open" ? 1
                                             : r.verdict === "blocked" ? 2 : r.verdict === "local" ? 5 : 3; }
                      return rank(a) - rank(b) || a.port - b.port;
                  });
    }
    readonly property int localCount: ((page.listen && page.listen.listeners) || [])
                                      .filter(function (r) { return r.verdict === "local"; }).length
    // Q-032 D6: the zone rules mean nothing while firewalld is not running (nyxus-listeners-check asks
    // systemd, read-only); every listener that is not local-only is then open on every network.
    readonly property bool fwOff: page.listenRead && page.listenError === "" && !!page.listen.firewall
                                  && page.listen.firewall.running === false
    function listenWho(r) {
        if (r.verdict === "local") return qsTr("This computer only");
        if (r.verdict === "tailnet-only") return qsTr("Your own devices (Tailscale) only");
        if (page.fwOff) return qsTr("Anyone on every network you are on: the firewall is not running");
        var open = (r.reach || []).filter(function (x) { return x.state !== "blocked"; });
        if (open.length === 0) return qsTr("Blocked by the firewall on every network you are on");
        return open.map(function (x) {
            var w = x.where === "tailnet" ? qsTr("your devices (Tailscale)")
                  : qsTr("%1 network (%2 zone)").arg(x.iface).arg(x.zone);
            return (x.state === "restricted" ? qsTr("%1, %2").arg(w).arg(x.via) : w);
        }).join(" · ");
    }
    function listenTitle(r) {
        var n = r.name && r.name !== "" ? r.name : (r.process ? String(r.process).split(" (pid")[0] : qsTr("Unknown program"));
        return qsTr("%1 · %2 %3").arg(n).arg(String(r.proto).toUpperCase()).arg(r.port);
    }

    Process {
        id: listenProc
        running: false
        command: ["sh", "-c",
            'PATH="${NYXUS_BIN_DIR:-/usr/local/bin}:$PATH"; '
          + 'command -v nyxus-listeners-check >/dev/null 2>&1 || { echo __NOTOOL__; exit 0; }; '
          + 'nyxus-listeners-check --json; true']
        stdout: StdioCollector {
            onStreamFinished: {
                var t = String(this.text).trim();
                page.listenRead = true;
                if (t.indexOf("__NOTOOL__") >= 0) { page.listenError = qsTr("The listening check (nyxus-listeners-check) is not installed"); return; }
                try { page.listen = JSON.parse(t); page.listenError = ""; }
                catch (e) { page.listenError = qsTr("The listening check gave no answer"); }
            }
        }
    }

    function zoneLabel(z) {
        if (!z)
            return "";
        var bits = [];
        if (z.name === page.defaultZone)
            bits.push(qsTr("default"));
        if (z.ifaces)
            bits.push(z.ifaces);
        return bits.length ? z.name + " · " + bits.join(" · ") : z.name;
    }

    readonly property var zoneOptions: page.zones.map(function (z) {
        return { value: z.name, label: page.zoneLabel(z) };
    })

    readonly property var svcMatches: {
        var f = page.svcFilter.trim().toLowerCase();
        var out = [{ value: "", label: qsTr("Pick a service") }];
        for (var i = 0; i < page.allServices.length && out.length < 61; ++i) {
            var s = page.allServices[i];
            if (page.services.indexOf(s) >= 0)
                continue;
            if (f === "" || s.toLowerCase().indexOf(f) >= 0)
                out.push({ value: s, label: s });
        }
        return out;
    }

    function validPort(p) {
        var m = /^(\d{1,5})(?:-(\d{1,5}))?$/.exec(String(p).trim());
        if (!m)
            return false;
        var a = parseInt(m[1], 10);
        var b = m[2] !== undefined ? parseInt(m[2], 10) : a;
        return a >= 1 && a <= 65535 && b >= a && b <= 65535;
    }

    readonly property var shownServices: page.services
    readonly property var shownPorts: page.ports

    function splitWords(t) {
        var s = String(t || "").trim();
        return s === "" ? [] : s.split(/\s+/);
    }

    function readLists() {
        if (!page.firewalldLive || page.zone === "")
            return;
        // SAVED config, read from firewalld's own zone file. Measured
        // 2026-11-20: on this machine every zone-settings query — runtime
        // `--list-services` included, not just `--permanent` — is polkit
        // `FirewallD1.config.info` = auth_admin_keep, so asking firewall-cmd
        // popped a password prompt on a plain page load. The zone XML is
        // world-readable: /etc/firewalld/zones/<zone>.xml when the zone was
        // ever changed, else the shipped /usr/lib/firewalld/zones copy. That
        // file IS what `--permanent` writes and `--reload` loads, so after
        // our own change it is also what is running.
        listProc.command = ["sh", "-c",
            'z="$1"; case "$z" in */*|""|.*) echo "bad=1"; exit 0;; esac; '
          + 'f="/etc/firewalld/zones/$z.xml"; [ -r "$f" ] || f="/usr/lib/firewalld/zones/$z.xml"; '
          + '[ -r "$f" ] || { echo "nofile=1"; exit 0; }; '
          + 'echo "file=$f"; '
          + 'sed -n \'s/.*<zone[^>]*target="\\([^"]*\\)".*/target=\\1/p\' "$f"; '
          + 'sed -n \'s/.*<service[^>]*name="\\([^"]*\\)".*/svc=\\1/p\' "$f"; '
          + 'sed -n \'s/.*<port[^>]*port="\\([^"]*\\)"[^>]*protocol="\\([^"]*\\)".*/port=\\1\\/\\2/p; '
          + 's/.*<port[^>]*protocol="\\([^"]*\\)"[^>]*port="\\([^"]*\\)".*/port=\\2\\/\\1/p\' "$f"',
            "sh", page.zone];
        listProc.running = true;
    }

    // One change = ONE helper run: `verb` is add-service | remove-service | add-port |
    // remove-port, `item` the service name or PORT/PROTO; the helper saves it
    // (--permanent) and reloads. Each value is a single argv element; the sh only
    // checks that the helper exists (exit 69 otherwise) and never sees them as code.
    readonly property string fwHelper: "/usr/local/libexec/nyxus-firewall-helper"
    function change(verb, item, what) {
        if (ruleWrite.running || page.zone === "")
            return;
        page.pendingWhat = what;
        page.ruleNote = "";
        ruleWrite.command = ["sh", "-c", 'h="$1"; shift; [ -x "$h" ] || exit 69; exec "$@"', "sh", page.fwHelper,
                             "env", page.rootPath, "timeout", "-k", "5", "60",
                             "/usr/bin/pkexec", page.fwHelper, verb, page.zone, String(item)];
        ruleWrite.running = true;
    }

    function failText(code, err) {
        if (code === 124 || code === 137)
            return qsTr("No answer to the password prompt within a minute, so nothing was changed.");
        if (code === 126 || code === 127)
            return qsTr("The password prompt was cancelled or refused, so nothing was changed.");
        if (code === 69)
            return qsTr("The firewall helper is not installed on this computer, so nothing was changed.");
        if (code === 2 && err !== "")
            return qsTr("Refused: %1. Nothing was changed.").arg(err.replace(/^nyxus-firewall-helper: /, ""));
        return err !== "" ? err : qsTr("firewall-cmd refused the change (exit %1).").arg(code);
    }

    Process {
        id: st
        running: false
        command: ["env", page.execPath, "nyxus-secure", "status"]   // TRK-3435
        stdout: StdioCollector {
            onStreamFinished: {
                var lines = String(this.text).split("\n");
                for (var i = 0; i < lines.length; ++i) {
                    if (lines[i].indexOf("firewall=") === 0)
                        page.fw = lines[i].slice(9).trim();
                }
            }
        }
    }

    Process {
        id: apply
        running: false
        command: ["env", page.rootPath,   // TRK-3435
                  "/usr/bin/pkexec", "nyxus-secure", "apply", page.applySpec]
        onExited: function (code) {
            page.lastOk = code === 0;
            page.lastNote = code === 0 ? qsTr("Firewall updated.") : qsTr("Could not change the firewall · it was cancelled or a tool is missing.");
            page.reload();
            backendProbe.running = true;
        }
    }

    // Which firewall is actually running, and (for firewalld) its zones.
    Process {
        id: backendProbe
        running: false
        command: ["sh", "-c",
            'printf "firewalld=%s\\n" "$(systemctl is-active firewalld 2>/dev/null)"; '
          + 'printf "ufw=%s\\n" "$(systemctl is-active ufw 2>/dev/null)"; '
          + 'command -v firewall-cmd >/dev/null 2>&1 && echo "fwcmd=1"; '
          + 'if [ "$(systemctl is-active firewalld 2>/dev/null)" = active ] && command -v firewall-cmd >/dev/null 2>&1; then '
          + '  printf "default=%s\\n" "$(firewall-cmd --get-default-zone 2>/dev/null)"; '
          + '  d=$(ip route show default 2>/dev/null | awk \'{for(i=1;i<=NF;i++) if($i=="dev"){print $(i+1); exit}}\'); '
          + '  printf "dev=%s\\n" "$d"; '
          + '  [ -n "$d" ] && printf "devzone=%s\\n" "$(firewall-cmd --get-zone-of-interface="$d" 2>/dev/null)"; '
          + '  firewall-cmd --get-active-zones 2>/dev/null | sed "s/^/az:/"; '
          + 'fi']
        stdout: StdioCollector {
            onStreamFinished: {
                var lines = String(this.text).split("\n");
                var fwd = "", ufw = "", devzone = "", zs = [], cur = null;
                page.hasFirewallCmd = false;
                page.defaultZone = "";
                page.routeDev = "";
                for (var i = 0; i < lines.length; ++i) {
                    var l = lines[i];
                    if (l.indexOf("firewalld=") === 0) fwd = l.slice(10).trim();
                    else if (l.indexOf("ufw=") === 0) ufw = l.slice(4).trim();
                    else if (l === "fwcmd=1") page.hasFirewallCmd = true;
                    else if (l.indexOf("default=") === 0) page.defaultZone = l.slice(8).trim();
                    else if (l.indexOf("dev=") === 0) page.routeDev = l.slice(4).trim();
                    else if (l.indexOf("devzone=") === 0) devzone = l.slice(8).trim();
                    else if (l.indexOf("az:") === 0) {
                        var body = l.slice(3);
                        if (body.length > 0 && body[0] !== " " && body[0] !== "\t") {
                            cur = { name: body.replace(/\s*\(.*\)\s*$/, "").trim(), ifaces: "" };
                            zs.push(cur);
                        } else if (cur) {
                            var t = body.trim();
                            if (t.indexOf("interfaces:") === 0)
                                cur.ifaces = t.slice(11).trim();
                            else if (t.indexOf("sources:") === 0 && t.slice(8).trim() !== "")
                                cur.ifaces = (cur.ifaces ? cur.ifaces + " · " : "") + t.slice(8).trim();
                        }
                    }
                }
                page.backend = fwd === "active" ? "firewalld" : (ufw === "active" ? "ufw" : "");
                if (page.defaultZone !== "") {
                    var seen = false;
                    for (var k = 0; k < zs.length; ++k)
                        if (zs[k].name === page.defaultZone) seen = true;
                    if (!seen)
                        zs.unshift({ name: page.defaultZone, ifaces: "" });
                }
                page.zones = zs;
                if (page.zone === "" || zs.every(function (z) { return z.name !== page.zone; }))
                    page.zone = devzone !== "" ? devzone : page.defaultZone;
                page.probed = true;
                if (page.firewalldLive) {
                    page.readLists();
                    if (page.allServices.length === 0)
                        svcProc.running = true;
                }
            }
        }
    }

    Process {
        id: listProc
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                var lines = String(this.text).split("\n");
                var sv = [], pt = [], tg = "";
                page.zoneFile = "";
                for (var i = 0; i < lines.length; ++i) {
                    var l = lines[i].trim();
                    if (l.indexOf("svc=") === 0 && sv.indexOf(l.slice(4)) < 0) sv.push(l.slice(4));
                    else if (l.indexOf("port=") === 0 && pt.indexOf(l.slice(5)) < 0) pt.push(l.slice(5));
                    else if (l.indexOf("file=") === 0) page.zoneFile = l.slice(5);
                    else if (l.indexOf("target=") === 0) tg = l.slice(7);
                }
                page.zoneTarget = tg;
                page.services = sv;
                page.ports = pt;
                page.listsRead = true;
            }
        }
        onExited: function (code) { if (code !== 0) { page.zoneFile = ""; page.listsRead = true; } }
    }

    Process {
        id: svcProc
        running: false
        command: ["firewall-cmd", "--get-services"]
        stdout: StdioCollector {
            onStreamFinished: page.allServices = page.splitWords(this.text).sort()
        }
        onExited: function (code) { if (code !== 0) page.allServices = []; }
    }

    Process {
        id: ruleWrite
        running: false
        stderr: StdioCollector { id: ruleWriteErr }
        // 0 saved and applied · 5 saved, but the reload did not run · anything else: not saved
        onExited: function (code) {
            var err = String(ruleWriteErr.text || "").trim();
            page.ruleOk = code === 0;
            page.ruleNote = code === 0
                ? qsTr("%1 · saved and applied. The lists below show the new rules.").arg(page.pendingWhat)
                : code === 5
                  ? qsTr("Saved, but applying it did not run: %1").arg(err.split("\n").pop())
                  : page.failText(code, err.split("\n").pop());
            page.readLists();
        }
    }

    // ── ONE STATE (suxyn batch 4) ───────────────────────────────────────
    // The page read two sources and showed both: "Protected · Firewall On" from nyxus-secure and
    // "firewalld is not running" from systemd. The state is now decided once, from both: set on AND a
    // firewall service running = on; set on with no service running = stopped (nothing is filtered);
    // set off = off. Every row below reads `fwState`.
    readonly property bool fwSetOn: page.fw === "on"
    readonly property string fwState: !page.probed ? "checking"
        : (!page.fwSetOn ? "off" : (page.backend !== "" ? "on" : "stopped"))
    property bool lastOk: true

    // ══ settings-hub-1211 · THE HERO (black from the glass) ══
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed; visible: active
        sourceComponent: SetHero {
            readonly property var outside: page.listenRows.filter(function (r) { return r.verdict !== "local"; })
            readonly property int odd: outside.filter(function (r) { return r.verdict === "unexpected" || r.verdict === "too-open"; }).length
            art: "wall"; artState: ({ on: page.fwState === "on", wait: page.fwState === "checking" })
            title: page.fwState === "checking" ? qsTr("Reading the firewall") : page.fwState === "on" ? qsTr("The firewall is on") : page.fwState === "stopped" ? qsTr("The firewall is not running") : qsTr("The firewall is off")
            status: page.fwState === "checking" ? qsTr("Reading") : page.fwState === "on" ? qsTr("Blocking") : page.fwState === "stopped" ? qsTr("Stopped") : qsTr("Open")
            statusTone: page.fwState === "checking" ? "dim" : page.fwState === "on" ? "ok" : "hot"
            sub: page.fwState === "checking" ? qsTr("Asking which firewall service runs") : page.fwState === "on" ? qsTr("Connections nobody asked for are turned away") : page.fwState === "stopped" ? qsTr("It is set to on, but no firewall service is running, so nothing is being blocked") : qsTr("Connections from outside are allowed")
            reads: [
                { label: qsTr("Zone"), value: page.zone !== "" ? page.zone.charAt(0).toUpperCase() + page.zone.slice(1) : "", words: true, note: page.backend !== "" ? page.backend : page.probed ? qsTr("no service running") : qsTr("Reading…") },
                { label: qsTr("Let in"), value: page.listsRead ? String(page.services.length + page.ports.length) : "", note: page.listsRead ? qsTr("%1 services, %2 ports").arg(page.services.length).arg(page.ports.length) : page.probed ? qsTr("rules not readable") : qsTr("Reading…") },
                { label: qsTr("Listening"), value: page.listenRead && page.listenError === "" ? String(outside.length) : "", note: !page.listenRead ? qsTr("Reading…") : page.listenError !== "" ? qsTr("not readable") : odd > 0 ? (odd === 1 ? qsTr("1 to look at") : qsTr("%1 to look at").arg(odd)) : qsTr("and %1 on this computer only").arg(page.localCount), hot: odd > 0, hotText: qsTr("LOOK") } ]
            problem: page.lastNote !== "" && !page.lastOk ? page.lastNote : ""
            note: page.lastNote !== "" && page.lastOk ? page.lastNote : ""
            SetButton { visible: page.fwState !== "checking"; primary: page.fwState !== "on"; icon: "shield"; text: page.fwState === "on" ? qsTr("Turn off") : page.fwState === "stopped" ? qsTr("Start") : qsTr("Turn on"); danger: page.fwState === "on"; confirmText: qsTr("Click again · connections from outside open"); busy: apply.running
                onClicked: { var spec = "firewall=" + (page.fwState === "on" ? "off" : "on"); page.applySpec = spec; apply.command = ["env", page.rootPath, "/usr/bin/pkexec", "nyxus-secure", "apply", spec]; apply.running = true; } }
            SetButton { text: qsTr("All protections"); icon: "lock"; onClicked: Bus.openSettings("security") }
        }
    }
    Loader { active: !Theme.mxBleed; visible: active; Layout.fillWidth: true; Layout.alignment: Qt.AlignTop
        sourceComponent: SetCard {
            heading: qsTr("Incoming")
            tone: page.tone
            note: qsTr("The firewall blocks unwanted connections from outside by default. Changing it may ask for your password.")

            // TRK-3427: turning the firewall OFF carries the two-tap danger ladder; turning it on is one
            // tap. ONE row: the state, and the one action it allows (the same row Security shows).
            SetRow {
                disc: page.fwState === "on" ? "security-high" : (page.fwState === "off" ? "security-low" : "security-medium")
                icon: "shield"
                implicitHeight: Theme.gramRowHero
                title: qsTr("Firewall")
                sub: page.fwState === "checking" ? qsTr("Checking…")
                     : page.fwState === "on" ? qsTr("On · blocking unwanted connections from outside")
                     : page.fwState === "stopped" ? qsTr("Set to on, but no firewall service is running · nothing is being blocked")
                     : qsTr("Off · connections from outside are allowed")

                Row {   // a hidden control takes no room in the row (batch 4)
                    SetButton {
                        visible: page.fwState !== "checking"
                        text: page.fwState === "on" ? qsTr("Turn off") : (page.fwState === "stopped" ? qsTr("Start") : qsTr("Turn on"))
                        danger: page.fwState === "on"
                        confirmText: qsTr("Click again · connections from outside open")
                        busy: apply.running
                        onClicked: {
                            var spec = "firewall=" + (page.fwState === "on" ? "off" : "on");
                            page.applySpec = spec;
                            apply.command = ["env", page.rootPath,   // TRK-3435
                                             "/usr/bin/pkexec", "nyxus-secure", "apply", spec];
                            apply.running = true;
                        }
                    }
                }
            }

            SetRow {
                visible: page.lastNote !== ""
                icon: page.lastOk ? "check" : "warn"
                title: page.lastOk ? qsTr("Done") : qsTr("Not changed")
                sub: page.lastNote
            }

            SetRow {
                icon: "shield"
                title: qsTr("More protections")
                sub: qsTr("System Shield, private DNS and address hiding are in Security")
                navigates: true
                onActivated: Bus.openSettings("security")
            }
        } }

    SetCard {
        heading: qsTr("Allowed services and ports")
        tone: page.tone
        note: qsTr("Everything not listed here is blocked from outside. Changes are saved for good, and you are asked for your password once.")

        SetRow {
            icon: "list"
            title: qsTr("Rules")
            sub: !page.probed ? qsTr("Checking…")
                 : (page.firewalldLive ? qsTr("Read from firewalld · everything not listed is blocked")
                    : (page.backend === "ufw"
                       ? qsTr("ufw is running · this page edits only firewalld rules")
                       : (!page.hasFirewallCmd ? qsTr("No supported firewall is installed")
                          : (page.fwSetOn ? qsTr("The firewall service is not running · its rules can be edited once it runs")
                                          : qsTr("The firewall is off · turn it on above to edit its rules")))))
            valueText: !page.probed ? "" : (page.firewalldLive ? "firewalld" : (page.backend === "ufw" ? "ufw" : ""))
        }

        SetRow {
            icon: "net"
            title: qsTr("Zone")
            // short enough to stay whole beside the zone list (it was cut at "…the highlighted o…")
            sub: page.routeDev !== ""
                 ? qsTr("Rules apply per zone · your connection: %1").arg(page.routeDev)
                 : qsTr("Rules apply per zone")
            available: page.firewalldLive && page.zones.length > 0
            unavailableReason: qsTr("Needs firewalld running")

            SetChoice {
                id: drvZone
                tone: page.tone
                value: page.zone
                options: page.zoneOptions
                onChosen: function (v) {
                    page.zone = String(v);
                    page.listsRead = false;
                    page.readLists();
                    // A pick assigns `value` inside SetChoice and cuts this
                    // binding; restore it so reloads still move the control.
                    drvZone.value = Qt.binding(function () { return page.zone; });
                }
            }
        }

        SetRow {
            visible: page.firewalldLive && page.listsRead && page.zoneFile === ""
            icon: "warn"
            title: qsTr("Rules not readable")
            sub: qsTr("Could not read the saved rules for this zone")
        }

        SetRow {
            visible: page.firewalldLive && page.listsRead && page.zoneTarget === "ACCEPT"
            icon: "warn"
            title: qsTr("Trusted zone")
            sub: qsTr("This zone lets every connection in · nothing is blocked on its interfaces, so there is nothing to allow here")
        }

        SetRow {
            visible: page.firewalldLive && page.listsRead && page.zoneTarget !== "ACCEPT"
                     && page.zoneFile !== "" && page.shownServices.length === 0 && page.shownPorts.length === 0
            icon: "check"
            title: qsTr("Nothing is let in")
            sub: qsTr("No service or port is allowed in this zone")
        }

        Repeater {
            model: page.firewalldLive ? page.shownServices : []
            delegate: SetRow {
                id: svcRow
                required property var modelData
                icon: "plug"
                title: qsTr("Service · %1").arg(String(svcRow.modelData))
                sub: qsTr("Let in from other devices on this zone")

                Row {   // a hidden control takes no room in the row (batch 4)
                    SetButton {
                        text: qsTr("Remove")
                        danger: true
                        confirmText: String(svcRow.modelData) === "ssh"
                                     ? qsTr("Click again · remote SSH on this zone stops")
                                     : qsTr("Click again to block it")
                        tone: page.tone
                        visible: !ruleWrite.running
                                 || page.pendingWhat === qsTr("Removed %1").arg(String(svcRow.modelData))
                        busy: ruleWrite.running
                              && page.pendingWhat === qsTr("Removed %1").arg(String(svcRow.modelData))
                        onClicked: page.change("remove-service", String(svcRow.modelData),
                                               qsTr("Removed %1").arg(String(svcRow.modelData)))
                    }
                }
            }
        }

        Repeater {
            model: page.firewalldLive ? page.shownPorts : []
            delegate: SetRow {
                id: portRow
                required property var modelData
                icon: "net"
                title: qsTr("Port · %1").arg(String(portRow.modelData))
                sub: qsTr("Let in from other devices on this zone")

                Row {   // a hidden control takes no room in the row (batch 4)
                    SetButton {
                        text: qsTr("Remove")
                        danger: true
                        confirmText: qsTr("Click again to block it")
                        tone: page.tone
                        visible: !ruleWrite.running
                                 || page.pendingWhat === qsTr("Removed %1").arg(String(portRow.modelData))
                        busy: ruleWrite.running
                              && page.pendingWhat === qsTr("Removed %1").arg(String(portRow.modelData))
                        onClicked: page.change("remove-port", String(portRow.modelData),
                                               qsTr("Removed %1").arg(String(portRow.modelData)))
                    }
                }
            }
        }

        // ── allow a service: find, pick, then the Allow row appears ──
        SetRow {
            icon: "search"
            title: qsTr("Find a service")
            sub: qsTr("Type part of a name (for example ssh, http, samba), then pick it below")
            available: page.firewalldLive
            unavailableReason: qsTr("Needs firewalld running")

            SetField {
                Layout.fillWidth: false
                implicitWidth: 200
                text: page.svcFilter
                placeholder: qsTr("Filter")
                onEdited: function (t) { page.svcFilter = t; }
            }
        }

        SetRow {
            icon: "plug"
            title: qsTr("Service to allow")
            sub: page.svcMatches.length > 60 ? qsTr("More than 60 known services match")
                 : page.plural(page.svcMatches.length - 1, qsTr("1 known service matches"), qsTr("%1 known services match"))
            available: page.firewalldLive && page.allServices.length > 0
            unavailableReason: qsTr("Needs firewalld running")

            SetChoice {
                id: drvSvcPick
                tone: page.tone
                segmentLimit: 0
                value: page.svcPick
                options: page.svcMatches
                emptyText: qsTr("No match")
                onChosen: function (v) {
                    page.svcPick = String(v);
                    // Restore the binding a pick cuts (see drvZone).
                    drvSvcPick.value = Qt.binding(function () { return page.svcPick; });
                }
            }
        }

        SetRow {
            visible: page.firewalldLive && page.svcPick !== ""
            icon: "plus"
            title: qsTr("Allow %1").arg(page.svcPick)
            sub: qsTr("Let in on zone %1 · asks for your password").arg(page.zone)

            Row {   // a hidden control takes no room in the row (batch 4)
                SetButton {
                    text: qsTr("Allow")
                    tone: page.tone
                    visible: !ruleWrite.running || page.pendingWhat === qsTr("Allowed %1").arg(page.svcPick)
                    busy: ruleWrite.running
                          && page.pendingWhat === qsTr("Allowed %1").arg(page.svcPick)
                    onClicked: {
                        var s = page.svcPick;
                        page.change("add-service", s, qsTr("Allowed %1").arg(s));
                        page.svcPick = "";
                    }
                }
            }
        }

        // ── allow a port: number, protocol, then the Allow row appears ──
        SetRow {
            icon: "net"
            title: qsTr("Port to allow")
            sub: page.portNum === "" ? qsTr("A number from 1 to 65535, or a range like 8000-8010")
                 : (page.validPort(page.portNum) ? qsTr("A valid port") : qsTr("That is not a valid port or range"))
            available: page.firewalldLive
            unavailableReason: qsTr("Needs firewalld running")

            SetField {
                Layout.fillWidth: false
                implicitWidth: 120
                text: page.portNum
                placeholder: qsTr("Port")
                numeric: true
                invalid: page.portNum !== "" && !page.validPort(page.portNum)
                onEdited: function (t) { page.portNum = t; }
            }
        }

        SetRow {
            icon: "net"
            title: qsTr("Protocol")
            sub: qsTr("TCP for most services · UDP for games, calls and streaming")
            available: page.firewalldLive
            unavailableReason: qsTr("Needs firewalld running")

            SetChoice {
                id: drvPortProto
                tone: page.tone
                value: page.portProto
                options: [ { value: "tcp", label: "TCP" }, { value: "udp", label: "UDP" } ]
                onChosen: function (v) {
                    page.portProto = String(v);
                    // A pick assigns `value` inside SetChoice and cuts this
                    // binding; restore it so Undo and reloads still move it.
                    drvPortProto.value = Qt.binding(function () { return page.portProto; });
                }
            }
        }

        SetRow {
            visible: page.firewalldLive && page.validPort(page.portNum)
            icon: "plus"
            title: qsTr("Allow %1/%2").arg(page.portNum.trim()).arg(page.portProto.toUpperCase())
            sub: qsTr("Let in on zone %1 · asks for your password").arg(page.zone)

            Row {   // a hidden control takes no room in the row (batch 4)
                SetButton {
                    text: qsTr("Allow")
                    tone: page.tone
                    visible: !ruleWrite.running
                    onClicked: {
                        var spec = page.portNum.trim() + "/" + page.portProto;
                        page.change("add-port", spec, qsTr("Allowed %1").arg(spec));
                        page.portNum = "";
                    }
                }
            }
        }

        SetRow {
            visible: page.ruleNote !== "" || ruleWrite.running
            icon: ruleWrite.running ? "clock" : (page.ruleOk ? "check" : "warn")
            title: ruleWrite.running ? qsTr("Waiting for the password prompt…")
                   : (page.ruleOk ? qsTr("Done") : qsTr("Not changed"))
            sub: ruleWrite.running ? page.pendingWhat : page.ruleNote
        }
    }

    SetCard {
        heading: qsTr("Listening on this computer")
        tone: page.tone
        note: qsTr("Programs that wait for connections, and who can reach each one on the networks you are on now. Read from the system, no password.")

        SetRow {
            icon: "net"
            title: !page.listenRead ? qsTr("Checking…")
                   : page.listenError !== "" ? page.listenError
                   : page.fwOff ? qsTr("The firewall is not running, so nothing is blocked")
                   : page.listen.ok ? qsTr("Only expected programs can be reached")
                   : qsTr("%1 need a look").arg(page.listen.findings)
            sub: !page.listenRead || page.listenError !== "" ? ""
                 : page.fwOff ? qsTr("firewalld is %1 · open to every network you join").arg(page.listen.firewall.state)

                 : qsTr("%1 reachable from outside · %2 on this computer only").arg(
                       ((page.listen.listeners || []).length - page.localCount)).arg(page.localCount)
            chip: !page.listenRead || page.listenError !== "" ? "" : page.fwOff ? qsTr("Firewall off")
                  : (page.listen.ok ? qsTr("Clean") : qsTr("Check"))
            chipTone: page.fwOff ? "hot" : page.listen.ok ? "ok" : "warn"
            SetButton {
                text: qsTr("Check again")
                icon: "refresh"
                small: true
                ghost: true
                tone: page.tone
                busy: listenProc.running
                onClicked: listenProc.running = true
            }
        }

        Repeater {
            model: page.listenRows
            // Q-032 D7: the row keeps its one approved caption line (who can reach it); the finding and
            // the program sit UNDER the row, wrapped, never cut off. The wrapper says isSetRow so the
            // card draws no second slab under it (the row draws its own).
            delegate: Column {
                id: lw
                required property var modelData
                readonly property bool isSetRow: true
                readonly property bool available: true
                readonly property string caption: lr.caption
                Layout.fillWidth: true
                width: parent ? parent.width : 0
                spacing: Theme.s2
                SetRow {

                    id: lr
                    width: lw.width
                    icon: lw.modelData.verdict === "unexpected" || lw.modelData.verdict === "too-open" ? "warn"
                          : lw.modelData.verdict === "local" ? "lock" : "net"
                    title: page.listenTitle(lw.modelData)
                    sub: page.listenWho(lw.modelData)
                    chip: lw.modelData.verdict === "unexpected" ? qsTr("Unexpected")
                          : lw.modelData.verdict === "too-open" ? qsTr("Too open")
                          : lw.modelData.verdict === "blocked" ? qsTr("Blocked")
                          : lw.modelData.verdict === "local" ? qsTr("Local")
                          : lw.modelData.verdict === "tailnet-only" ? qsTr("Your devices") : qsTr("Expected")
                    chipTone: lw.modelData.verdict === "unexpected" || lw.modelData.verdict === "too-open" ? "hot"
                              : lw.modelData.verdict === "blocked" ? "warn" : lw.modelData.verdict === "local" ? "dim" : "ok"
                }
                Repeater {
                    model: lw.modelData.problems || []
                    Text {
                        required property string modelData
                        x: Theme.s6 + 32 + Theme.s5          // under the row's text (icon slot + gap)
                        width: lw.width - x - Theme.s6
                        text: modelData
                        color: Theme.mxBleed ? Theme.mbW : Theme.warnMi
                        wrapMode: Text.Wrap
                        font.family: Theme.fUi; font.pixelSize: Theme.tCaption + 1
                        renderType: Theme.textCrisp
                    }
                }
                Text {
                    visible: !!lw.modelData.process
                    x: Theme.s6 + 32 + Theme.s5
                    width: lw.width - x - Theme.s6
                    bottomPadding: Theme.s3
                    text: qsTr("Program: %1").arg(lw.modelData.process || "")
                    color: Theme.swBody
                    wrapMode: Text.Wrap
                    font.family: Theme.fUi; font.pixelSize: Theme.tCaption + 1
                    renderType: Theme.textCrisp
                }
            }
        }


        SetRow {
            visible: page.listenRead && page.localCount > 0
            icon: "lock"
            title: page.showLocal ? qsTr("Hide programs only this computer can reach")
                                  : qsTr("Show %1 programs only this computer can reach").arg(page.localCount)
            sub: qsTr("They listen on 127.0.0.1 or ::1: nothing from outside can connect to them")
            SetSwitch {
                checked: page.showLocal
                onToggled: page.showLocal = !page.showLocal
            }
        }

        SetRow {
            visible: page.listenRead && page.listenError === ""
            icon: "doc"
            title: qsTr("Expected programs")
            sub: qsTr("Built-in system services, plus /etc/nyxus/listeners.allow and ~/.config/nyxus/listeners.allow for your own. One line each: protocol, port, name, where it may be reached.")
        }
    }
}
