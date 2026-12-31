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

    // T-0239 · ONE STATE PER READING. "unread" and "reading" say so, "good" is the only state that may claim anything,
    // "failed" says it could not be read. Every row, tile, chip and button of a reading asks its state and nothing else.
    // `answered` comes exactly once per run: a tool that died has its code, one that could not be started has -1
    // (Quickshell sends no `exited` then, and the old handlers waited for one).
    component Reading: Process {
        id: rd
        property int _code: -1
        property string _out: ""
        property bool _again: false
        signal answered(int code, string text)
        // after a change: an answer from now on, not the one that may be under way from before it
        function fresh() { if (rd.running) rd._again = true; else rd.running = true; }
        stdout: StdioCollector { onStreamFinished: rd._out = String(this.text) }
        onExited: function (code, status) { rd._code = code === 0 && Number(status) !== 0 ? -1 : code; }
        onRunningChanged: {
            if (rd.running) { rd._code = -1; rd._out = ""; return; }
            const c = rd._code, t = rd._out;
            rd._code = -1; rd._out = "";
            if (rd._again) { rd._again = false; rd.running = true; return; }
            rd.answered(c, t);
        }
    }
    function parsed(text) { try { return JSON.parse(text); } catch (e) { return null; } }
    // every reader has a time limit: one that never ends is a reading that failed, and what it started ends with it
    function within(secs, argv) { return ["timeout", "-k", "2", String(secs)].concat(argv); }
    // asked again while the page is in view (the listening check, the rules after a change made here): a good answer
    // stands until the next one is in, a failed one gives way to "reading"
    function again(state) { return state === "good" ? "good" : "reading"; }

    property string fw: ""                     // "on" | "off", as nyxus-secure says it
    property string secState: "unread"         // nyxus-secure status
    property string probeState: "unread"       // systemd: which firewall service runs, and firewalld's zones
    property string listsState: "unread"       // the rules of `zone`
    property string svcState: "unread"         // the services firewalld knows
    property string lisState: "unread"         // nyxus-listeners-check
    property string lastNote: ""
    property string applySpec: ""

    // ── rules state (all read from firewalld) ───────────────────────────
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
    property int otherRules: 0           // rich rules and the like: in the zone, but not a service or port row
    property string listsFor: ""         // the zone those lists belong to
    property string connZone: ""         // the zone of the connection in use
    property var allServices: []
    property string svcFilter: ""
    property string svcPick: ""
    property string portNum: ""
    property string portProto: "tcp"
    property string ruleNote: ""
    property string pendingWhat: ""      // human label of the change in flight
    property int ruleCode: 0
    readonly property bool ruleOk: page.ruleCode === 0
    property bool ruleReread: false      // a change went through and its lists are being read back
    function plural(n, one, many) { return Number(n) === 1 ? one : many.arg(n); }
    readonly property string letIn: qsTr("%1, %2").arg(page.plural(page.services.length, qsTr("1 service"), qsTr("%1 services")))
                                                  .arg(page.plural(page.ports.length, qsTr("1 port"), qsTr("%1 ports")))

    readonly property bool firewalldLive: page.backend === "firewalld" && page.hasFirewallCmd

    // the rules can be shown and changed only while the page knows that firewalld runs
    readonly property bool rulesLive: page.firewalldLive && page.fwState === "on"
    readonly property bool listsGood: page.rulesLive && page.listsState === "good"
    readonly property bool trusted: page.listsGood && page.zoneTarget === "ACCEPT"

    // Whether the firewall is on is judged from ONE round: both answers go to "reading" together, and each comes from a
    // run that begins now. An "on" from this round beside a systemd answer from the one before read "not running" (VER-0561).
    function judge() {
        page.secState = "reading"; page.probeState = "reading";
        st.fresh(); backendProbe.fresh();
    }
    // Shown for the first time, shown again, Try again, or changed from here: no answer from before counts any more. The
    // rules and the services follow the probe, which asks for them by itself (readLists).
    function reload() {
        page.lisState = "reading"; page.svcState = "reading"; page.listsState = "reading"; page.listsFor = "";
        page.judge();
        listenProc.fresh();
    }
    // Re-read when the Settings window is shown again, so nothing here is
    // a stale answer from before the setting changed elsewhere.
    onReshown: {
        page.lastNote = "";          // they left: what an earlier press answered is told (lastOk stays: its button may still be ending)
        if (!ruleWrite.running) page.ruleNote = "";
        page.reload();
    }
    Component.onCompleted: page.reload()

    // ── listening programs (nyxus-listeners-check) ──────────────────────
    property var listen: ({})
    property string listenError: ""
    property bool showLocal: false
    readonly property var lisList: page.lisState === "good" ? page.listen.listeners : []
    readonly property var listenRows: {
        var all = page.lisList;
        return all.filter(function (r) { return page.showLocal || r.verdict !== "local"; })
                  .sort(function (a, b) {
                      function rank(r) { return r.verdict === "unexpected" ? 0 : r.verdict === "too-open" ? 1
                                             : r.verdict === "blocked" ? 2 : r.verdict === "local" ? 5 : 3; }
                      return rank(a) - rank(b) || a.port - b.port;
                  });
    }
    readonly property int localCount: page.lisList
                                      .filter(function (r) { return r.verdict === "local"; }).length
    // T-0122: a program the firewall blocks is not reachable from outside, and was counted as if it were
    readonly property int openCount: page.lisList
                                     .filter(function (r) { return r.verdict !== "local" && r.verdict !== "blocked"; }).length
    // Q-032 D6: the zone rules mean nothing while firewalld is not running (nyxus-listeners-check asks
    // systemd, read-only); every listener that is not local-only is then open on every network.
    readonly property bool lisGood: page.lisState === "good"
    // "unknown" is systemd not answering: that is not a firewall that does not run
    readonly property bool lisFwUnknown: page.lisGood && page.listen.firewall.state === "unknown"
    readonly property bool fwOff: page.lisGood && !page.lisFwUnknown && page.listen.firewall.running === false
    function listenWho(r) {
        if (r.verdict === "local") return qsTr("This computer only");
        if (r.verdict === "tailnet-only") return qsTr("Your own devices (Tailscale) only");
        if ((r.reach || []).length === 0) return r.scope === "link" ? qsTr("Only devices on the same cable or Wi-Fi") : qsTr("You are on no network it listens on now");
        if (page.lisFwUnknown) return qsTr("Not known: it could not be checked whether the firewall is running");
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

    Reading {
        id: listenProc
        running: false
        command: page.within(20, ["sh", "-c",
            'PATH="${NYXUS_BIN_DIR:-/usr/local/bin}:$PATH"; '
          + 'command -v nyxus-listeners-check >/dev/null 2>&1 || { echo __NOTOOL__; exit 0; }; '
          + 'nyxus-listeners-check --json; true'])
        // it goes on without `ss` or `nmcli` and then answers "ok, nobody listens": only its error text says so
        stderr: StdioCollector { id: listenErr }
        onAnswered: function (code, text) {
            const d = page.parsed(text);
            const half = /^nyxus-listeners-check: (ss|nmcli)[ :]/m.test(String(listenErr.text || ""));
            const good = code === 0 && !half && !!d && typeof d.ok === "boolean" && typeof d.findings === "number" && !!d.firewall && typeof d.firewall.running === "boolean"
                         && Array.isArray(d.listeners) && d.listeners.every(function (r) { return !!r && !!r.proto && Number(r.port) > 0 && !!r.verdict; });
            page.listenError = good ? "" : text.indexOf("__NOTOOL__") >= 0 ? qsTr("The listening check (nyxus-listeners-check) is not installed")
                             : half ? qsTr("The listening check could not read everything it needs") : qsTr("The listening check gave no answer");
            if (!good) page.lisState = "failed";        // before the fields go: bindings read them while it is good
            page.listen = good ? d : ({});
            if (good) page.lisState = "good";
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

    readonly property var svcFound: {
        var f = page.svcFilter.trim().toLowerCase();
        return page.allServices.filter(function (s) { return page.services.indexOf(s) < 0 && (f === "" || s.toLowerCase().indexOf(f) >= 0); });
    }
    readonly property var svcMatches: [{ value: "", label: qsTr("Pick a service") }].concat(
        page.svcFound.slice(0, 60).map(function (s) { return { value: s, label: s }; }))

    function validPort(p) {
        var m = /^(\d{1,5})(?:-(\d{1,5}))?$/.exec(String(p).trim());
        if (!m)
            return false;
        var a = parseInt(m[1], 10);
        var b = m[2] !== undefined ? parseInt(m[2], 10) : a;
        return a >= 1 && a <= 65535 && b >= a && b <= 65535;
    }

    readonly property var shownServices: page.listsGood ? page.services : []
    readonly property var shownPorts: page.listsGood ? page.ports : []

    function splitWords(t) {
        var s = String(t || "").trim();
        return s === "" ? [] : s.split(/\s+/);
    }

    function readLists() {
        if (!page.firewalldLive || page.zone === "") {
            page.listsFor = "";
            page.listsState = page.firewalldLive ? "failed" : "unread";     // it runs, but nobody says which zone
            return;
        }
        page.listsState = page.listsFor === page.zone ? page.again(page.listsState) : "reading";    // never the zone before
        page.listsFor = page.zone;
        // SAVED config, read from firewalld's own zone file. Measured
        // 2026-11-20: on this machine every zone-settings query — runtime
        // `--list-services` included, not just `--permanent` — is polkit
        // `FirewallD1.config.info` = auth_admin_keep, so asking firewall-cmd
        // popped a password prompt on a plain page load. The zone XML is
        // world-readable: /etc/firewalld/zones/<zone>.xml when the zone was
        // ever changed, else the shipped /usr/lib/firewalld/zones copy. That
        // file IS what `--permanent` writes and `--reload` loads, so after
        // our own change it is also what is running.
        listProc.command = page.within(10, ["sh", "-c",
            'z="$1"; case "$z" in */*|""|.*) echo "bad=1"; exit 0;; esac; '
          + 'f="/etc/firewalld/zones/$z.xml"; [ -r "$f" ] || f="/usr/lib/firewalld/zones/$z.xml"; '
          + '[ -r "$f" ] || { echo "nofile=1"; exit 0; }; '
          // Only a zone file is a reading. What stands inside a <rule> belongs to that rule (it may refuse the
          // service it names), so those are counted, never listed as let in.
          + 'grep -q "<zone" "$f" || { echo "bad=1"; exit 0; }; '
          + 'c=$(sed -e "s/<rule[ >].*<\\/rule>//g" -e "/<rule[ >]/,/<\\/rule>/d" "$f") || { echo "bad=1"; exit 0; }; '
          + 'echo "file=$f"; '
          + 'printf "other=%s\\n" "$(( $(grep -cE "<rule[ >]" "$f") + $(printf "%s\\n" "$c" | grep -cE "<(source-port|protocol|forward-port) ") ))"; '
          + 'printf "%s\\n" "$c" | sed -n \'s/.*<zone[^>]*target="\\([^"]*\\)".*/target=\\1/p; '
          + 's/.*<service[^>]*name="\\([^"]*\\)".*/svc=\\1/p; '
          + 's/.*<port[^>]*port="\\([^"]*\\)"[^>]*protocol="\\([^"]*\\)".*/port=\\1\\/\\2/p; '
          + 's/.*<port[^>]*protocol="\\([^"]*\\)"[^>]*port="\\([^"]*\\)".*/port=\\2\\/\\1/p\'',
            "sh", page.zone]);
        listProc.fresh();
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

    Reading {
        id: st
        running: false
        command: page.within(10, ["env", page.execPath, "nyxus-secure", "status"])   // TRK-3435
        onAnswered: function (code, text) {
            // T-0229: no firewall= line is not "off", it is not knowing. A word that is neither is no answer either.
            const m = /^firewall=[ \t]*(on|off)[ \t]*$/m.exec(text);
            const good = code === 0 && !!m;
            page.fw = good ? m[1] : "";
            page.secState = good ? "good" : "failed";
        }
    }

    Reading {
        id: apply
        running: false
        command: ["env", page.rootPath, "timeout", "-k", "5", "60",   // TRK-3435
                  "/usr/bin/pkexec", "nyxus-secure", "apply", page.applySpec]
        onAnswered: function (code) {
            page.lastOk = code === 0;
            page.lastNote = code === 0 ? qsTr("Firewall updated.")
                : code === 124 || code === 137 ? qsTr("No answer to the password prompt within a minute, so nothing was changed.")
                : code === 126 || code === 127 ? qsTr("Could not change the firewall · it was cancelled or a tool is missing.")
                                               : qsTr("Could not change the firewall · the tool stopped with exit %1.").arg(code);
            page.reload();
        }
    }
    function press() {
        if (page.fwState === "unknown") { page.reload(); return; }
        page.lastNote = ""; page.lastOk = true;
        page.applySpec = "firewall=" + (page.fwState === "on" ? "off" : "on");
        apply.running = true;
    }

    // Which firewall is actually running, and (for firewalld) its zones.
    Reading {
        id: backendProbe
        running: false
        command: page.within(15, ["sh", "-c",
            'printf "firewalld=%s\\n" "$(systemctl is-active firewalld 2>/dev/null)"; '
          + 'printf "ufw=%s\\n" "$(systemctl is-active ufw 2>/dev/null)"; '
          + 'command -v firewall-cmd >/dev/null 2>&1 && echo "fwcmd=1"; '
          + 'if [ "$(systemctl is-active firewalld 2>/dev/null)" = active ] && command -v firewall-cmd >/dev/null 2>&1; then '
          + '  printf "default=%s\\n" "$(firewall-cmd --get-default-zone 2>/dev/null)"; '
          + '  d=$(ip route show default 2>/dev/null | awk \'{for(i=1;i<=NF;i++) if($i=="dev"){print $(i+1); exit}}\'); '
          + '  printf "dev=%s\\n" "$d"; '
          + '  [ -n "$d" ] && printf "devzone=%s\\n" "$(firewall-cmd --get-zone-of-interface="$d" 2>/dev/null)"; '
          + '  firewall-cmd --get-active-zones 2>/dev/null | sed "s/^/az:/"; '
          + 'fi'])
        onAnswered: function (code, text) {
            var lines = code === 0 ? text.split("\n") : [];      // cut off at its limit: half an answer is none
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
            // `is-active` always prints a word; silence is systemd not answering, not "nothing runs"
            if (/^(activating|deactivating)$/.test(fwd)) { settle.restart(); page.probeState = "reading"; return; }
            const up = fwd === "active" || fwd === "reloading";
            page.backend = up ? "firewalld" : (ufw === "active" ? "ufw" : "");
            if (page.defaultZone !== "") {
                var seen = false;
                for (var k = 0; k < zs.length; ++k)
                    if (zs[k].name === page.defaultZone) seen = true;
                if (!seen)
                    zs.unshift({ name: page.defaultZone, ifaces: "" });
            }
            page.zones = zs;
            page.connZone = devzone !== "" ? devzone : page.defaultZone;
            if (page.zone === "" || zs.every(function (z) { return z.name !== page.zone; }))
                page.zone = page.connZone;
            page.probeState = up || fwd !== "" && ufw !== "" ? "good" : "failed";
            page.readLists();
            if (page.firewalldLive && page.svcState !== "good") { page.svcState = "reading"; svcProc.fresh(); }
        }
    }
    Timer { id: settle; interval: 1000; onTriggered: page.judge() }

    Reading {
        id: listProc
        running: false
        onAnswered: function (code, text) {
            const sv = [], pt = [];
            let tg = "", file = "", other = 0;
            for (const raw of text.split("\n")) {
                const l = raw.trim();
                if (l.indexOf("svc=") === 0 && sv.indexOf(l.slice(4)) < 0) sv.push(l.slice(4));
                else if (l.indexOf("port=") === 0 && pt.indexOf(l.slice(5)) < 0) pt.push(l.slice(5));
                else if (l.indexOf("file=") === 0) file = l.slice(5);
                else if (l.indexOf("target=") === 0) tg = l.slice(7);
                else if (l.indexOf("other=") === 0) other = Number(l.slice(6)) || 0;
            }
            // VER-0548: no file is no reading, and neither is half of one
            const good = code === 0 && file !== "";
            page.zoneFile = good ? file : "";
            page.zoneTarget = good ? tg : "";
            page.services = good ? sv : [];
            page.ports = good ? pt : [];
            page.otherRules = good ? other : 0;
            page.listsState = good ? "good" : "failed";
            if (page.ruleReread) {
                page.ruleReread = false;
                if (good) page.ruleNote = qsTr("%1 · saved and applied. The lists below show the new rules.").arg(page.pendingWhat);
            }
        }
    }

    Reading {
        id: svcProc
        running: false
        command: page.within(10, ["firewall-cmd", "--get-services"])
        onAnswered: function (code, text) {
            page.allServices = code === 0 ? page.splitWords(text).sort() : [];
            page.svcState = page.allServices.length > 0 ? "good" : "failed";
        }
    }

    Reading {
        id: ruleWrite
        running: false
        stderr: StdioCollector { id: ruleWriteErr }
        // 0 saved and applied · 5 saved, but the reload did not run · anything else: not saved
        onAnswered: function (code) {
            var err = String(ruleWriteErr.text || "").trim();
            page.ruleCode = code;
            page.ruleReread = code === 0;
            page.ruleNote = code === 0
                ? qsTr("%1 · saved and applied.").arg(page.pendingWhat)          // the lists are named once they are read back
                : code === 5
                  ? qsTr("Saved, but applying it did not run: %1").arg(err.split("\n").pop())
                  : page.failText(code, err.split("\n").pop());
            page.readLists();
            if (code === 0) { page.lisState = "reading"; listenProc.fresh(); }  // who can reach what changed with it
        }
    }

    // ── ONE STATE (suxyn batch 4) ───────────────────────────────────────
    // The page read two sources and showed both: "Protected · Firewall On" from nyxus-secure and
    // "firewalld is not running" from systemd. The state is now decided once, from both: set on AND a
    // firewall service running = on; set on with no service running = stopped (nothing is filtered);
    // set off = off. Every row below reads `fwState`.
    readonly property bool fwSetOn: page.fw === "on"
    // T-0229: "checking" waits for both answers, and a failure of either is "unknown", never "off": a protected
    // machine must not be offered Turn on by a read that died, nor called unprotected because systemd was silent.
    // VER-0548: an answer that worked earlier is not current, so it puts no "Blocking" and no button on screen.
    function waits(state) { return state === "unread" || state === "reading"; }
    readonly property string fwState: page.waits(page.secState) || page.waits(page.probeState) ? "checking"
        : page.secState === "failed" || page.probeState === "failed" ? "unknown"
        : page.fwSetOn ? (page.backend !== "" ? "on" : "stopped")
        : page.backend === "firewalld" ? "unknown"         // the two answers contradict each other
        : page.backend === "ufw" ? "other" : "off"
    readonly property string fwWhy: page.fwState !== "unknown" ? ""
        : page.secState === "failed" ? qsTr("The state reader (nyxus-secure) is missing or failed, so this page cannot say whether the firewall is on.")
        : page.probeState === "failed" ? qsTr("The system did not say which firewall service runs, so this page cannot say whether the firewall is on.")
        : qsTr("nyxus-secure and the system disagree about the firewall, so this page cannot say whether it is on.")
    readonly property string pressText: page.fwState === "on" ? qsTr("Turn off") : page.fwState === "unknown" ? qsTr("Try again")
        : page.fwState === "stopped" ? qsTr("Start") : qsTr("Turn on")
    property bool lastOk: true

    // ══ settings-hub-1211 · THE HERO (black from the glass) ══
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed; visible: active
        sourceComponent: SetHero {
            readonly property var outside: page.listenRows.filter(function (r) { return r.verdict !== "local"; })
            readonly property int odd: page.lisFwUnknown ? 0 : outside.filter(function (r) { return r.verdict === "unexpected" || r.verdict === "too-open"; }).length
            // the zone in use lets everything in: the firewall runs, but it turns nothing away there
            readonly property bool open: page.trusted && page.zone === page.connZone
            art: "wall"; artState: ({ on: page.fwState === "on" && !open, wait: page.fwState === "checking" || page.fwState === "unknown" || page.fwState === "other" })   // not known: the wall stands, no tick and no cross
            title: page.fwState === "checking" ? qsTr("Reading the firewall") : page.fwState === "unknown" ? qsTr("The firewall could not be read") : page.fwState === "on" ? qsTr("The firewall is on") : page.fwState === "stopped" ? qsTr("The firewall is not running") : page.fwState === "other" ? qsTr("Another firewall is running") : qsTr("The firewall is off")
            status: page.fwState === "checking" ? qsTr("Reading") : page.fwState === "unknown" ? qsTr("Not read") : page.fwState === "on" ? (open ? qsTr("Open") : qsTr("Blocking")) : page.fwState === "stopped" ? qsTr("Stopped") : page.fwState === "other" ? "ufw" : qsTr("Open")
            statusTone: page.fwState === "checking" || page.fwState === "unknown" || page.fwState === "other" ? "dim" : page.fwState === "on" && !open ? "ok" : "hot"
            sub: page.fwState === "checking" ? qsTr("Asking which firewall service runs")
                 : page.fwState === "unknown" ? (page.secState === "failed" ? qsTr("nyxus-secure did not answer, so nothing is known or changed — the firewall may well be on") : qsTr("Nothing is known or changed — the firewall may well be on"))
                 : page.fwState === "on" ? (open ? qsTr("The zone in use trusts everyone, so no connection is turned away") : qsTr("Connections nobody asked for are turned away"))
                 : page.fwState === "stopped" ? qsTr("It is set to on, but no firewall service is running, so nothing is being blocked")
                 : page.fwState === "other" ? qsTr("ufw is running · this page edits only firewalld rules") : qsTr("Connections from outside are allowed")
            reads: [
                { label: qsTr("Zone"), value: page.probeState === "good" && page.backend === "firewalld" && page.zone !== "" ? page.zone.charAt(0).toUpperCase() + page.zone.slice(1) : "", words: true, note: page.probeState === "failed" ? qsTr("could not be read") : page.probeState !== "good" ? qsTr("Reading…") : page.backend === "" ? qsTr("no service running") : page.backend === "firewalld" && page.zone === "" ? qsTr("could not be read") : page.backend },
                { label: qsTr("Let in"), value: page.trusted ? qsTr("All") : page.listsGood ? String(page.services.length + page.ports.length) : "", words: page.trusted,
                  note: page.fwState === "checking" ? qsTr("Reading…") : page.fwState === "unknown" ? qsTr("not known") : page.fwState === "off" ? qsTr("off · its rules return with it") : page.fwState === "stopped" ? qsTr("no service running") : page.fwState === "other" ? qsTr("ufw keeps its own rules")
                        : !page.firewalldLive ? qsTr("rules not readable") : page.listsState === "failed" ? qsTr("could not be read") : page.listsState !== "good" ? qsTr("Reading…") : page.trusted ? qsTr("a trusted zone")
                        : page.otherRules > 0 ? qsTr("%1 and other rules").arg(page.letIn) : page.letIn },
                { label: qsTr("Listening"), value: page.lisGood ? String(outside.length) : "", note: page.lisState === "failed" ? qsTr("not readable") : !page.lisGood ? qsTr("Reading…") : page.lisFwUnknown ? qsTr("the firewall is not known") : odd > 0 ? (odd === 1 ? qsTr("1 to look at") : qsTr("%1 to look at").arg(odd)) : qsTr("and %1 on this computer only").arg(page.localCount), hot: odd > 0, hotText: qsTr("LOOK") } ]
            // the press's own answer stays beside a read that failed after it
            problem: [page.fwWhy, page.lastOk ? "" : page.lastNote].filter(function (x) { return x !== ""; }).join(" ")
            note: page.lastNote !== "" && page.lastOk ? page.lastNote : ""
            SetButton { visible: page.fwState !== "checking" && page.fwState !== "other"; primary: page.fwState !== "on"; icon: "shield"; text: page.pressText; danger: page.fwState === "on"; confirmText: page.fwState === "unknown" ? "" : qsTr("Click again · connections from outside open"); busy: apply.running
                doneText: page.lastOk ? qsTr("Done") : page.pressText; onClicked: page.press() }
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
                     : page.fwState === "unknown" ? page.fwWhy
                     : page.fwState === "other" ? qsTr("ufw is running · this page edits only firewalld rules")
                     : page.trusted && page.zone === page.connZone ? qsTr("The zone in use trusts everyone, so no connection is turned away")
                     : page.fwState === "on" ? qsTr("On · blocking unwanted connections from outside")
                     : page.fwState === "stopped" ? qsTr("Set to on, but no firewall service is running · nothing is being blocked")
                     : qsTr("Off · connections from outside are allowed")

                Row {   // a hidden control takes no room in the row (batch 4)
                    SetButton {
                        visible: page.fwState !== "checking" && page.fwState !== "other"
                        text: page.pressText
                        danger: page.fwState === "on"
                        confirmText: page.fwState === "unknown" ? "" : qsTr("Click again · connections from outside open")
                        busy: apply.running
                        doneText: page.lastOk ? qsTr("Done") : page.pressText
                        onClicked: page.press()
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
        note: page.listsGood && !page.trusted && page.otherRules === 0
              ? qsTr("Everything not listed here is blocked from outside. Changes are saved for good, and you are asked for your password once.")
              : qsTr("Changes are saved for good, and you are asked for your password once.")

        SetRow {
            icon: "list"
            title: qsTr("Rules")
            sub: page.fwState === "checking" || page.rulesLive && page.waits(page.listsState) ? qsTr("Checking…")
                 : page.fwState === "unknown" ? qsTr("The firewall could not be read, so nothing is offered here")
                 : (page.rulesLive ? (page.listsState === "failed" ? qsTr("firewalld is running, but the rules of this zone could not be read")
                                      : page.trusted ? qsTr("Read from firewalld · this zone lets everything in")
                                      : page.otherRules > 0 ? page.plural(page.otherRules, qsTr("Read from firewalld · 1 rule of another kind is not listed here"),
                                                                          qsTr("Read from firewalld · %1 rules of another kind are not listed here"))
                                      : qsTr("Read from firewalld · everything not listed is blocked"))
                    : page.backend === "firewalld" ? qsTr("firewalld is running, but its tool (firewall-cmd) is missing")
                    : (page.backend === "ufw"
                       ? qsTr("ufw is running · this page edits only firewalld rules")
                       : (!page.hasFirewallCmd ? qsTr("No supported firewall is installed")
                          : (page.fwSetOn ? qsTr("The firewall service is not running · its rules can be edited once it runs")
                                          : qsTr("The firewall is off · turn it on above to edit its rules")))))
            valueText: page.probeState === "good" ? page.backend : ""
        }

        SetRow {
            icon: "net"
            title: qsTr("Zone")
            // short enough to stay whole beside the zone list (it was cut at "…the highlighted o…")
            sub: page.routeDev !== ""
                 ? qsTr("Rules apply per zone · your connection: %1").arg(page.routeDev)
                 : qsTr("Rules apply per zone")
            available: page.rulesLive && page.zones.length > 0
            unavailableReason: qsTr("Needs firewalld running")

            SetChoice {
                id: drvZone
                tone: page.tone
                value: page.zone
                options: page.zoneOptions
                onChosen: function (v) {
                    page.zone = String(v);
                    page.readLists();
                    // A pick assigns `value` inside SetChoice and cuts this
                    // binding; restore it so reloads still move the control.
                    drvZone.value = Qt.binding(function () { return page.zone; });
                }
            }
        }

        SetRow {
            visible: page.rulesLive && page.listsState === "failed"
            icon: "warn"
            title: qsTr("Rules not readable")
            sub: qsTr("Could not read the saved rules for this zone")
        }

        SetRow {
            visible: page.trusted
            icon: "warn"
            title: qsTr("Trusted zone")
            sub: qsTr("This zone lets every connection in · nothing is blocked on its interfaces, so there is nothing to allow here")
        }

        SetRow {
            visible: page.listsGood && !page.trusted && page.otherRules === 0
                     && page.shownServices.length === 0 && page.shownPorts.length === 0
            icon: "check"
            title: qsTr("Nothing is let in")
            sub: qsTr("No service or port is allowed in this zone")
        }

        Repeater {
            model: page.shownServices
            delegate: SetRow {
                id: svcRow
                required property var modelData
                icon: "plug"
                title: qsTr("Service · %1").arg(String(svcRow.modelData))
                sub: qsTr("Let in from other devices on this zone")

                Row {   // a hidden control takes no room in the row (batch 4)
                    SetButton {
                        text: qsTr("Remove")
                        doneText: page.ruleOk ? qsTr("Done") : qsTr("Remove")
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
            model: page.shownPorts
            delegate: SetRow {
                id: portRow
                required property var modelData
                icon: "net"
                title: qsTr("Port · %1").arg(String(portRow.modelData))
                sub: qsTr("Let in from other devices on this zone")

                Row {   // a hidden control takes no room in the row (batch 4)
                    SetButton {
                        text: qsTr("Remove")
                        doneText: page.ruleOk ? qsTr("Done") : qsTr("Remove")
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
            sub: page.svcState === "failed" ? qsTr("The list of known services could not be read · a port can still be allowed below")
                 : page.svcState !== "good" ? qsTr("Reading the list of known services")
                 : qsTr("Type part of a name (for example ssh, http, samba), then pick it below")
            available: page.rulesLive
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
            sub: page.svcFound.length > 60 ? qsTr("More than 60 known services match")
                 : page.plural(page.svcFound.length, qsTr("1 known service matches"), qsTr("%1 known services match"))
            available: page.rulesLive && page.svcState === "good"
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
            visible: page.rulesLive && page.svcPick !== ""
            icon: "plus"
            title: qsTr("Allow %1").arg(page.svcPick)
            sub: qsTr("Let in on zone %1 · asks for your password").arg(page.zone)

            Row {   // a hidden control takes no room in the row (batch 4)
                SetButton {
                    text: qsTr("Allow")
                    doneText: page.ruleOk ? qsTr("Done") : qsTr("Allow")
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
            available: page.rulesLive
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
            available: page.rulesLive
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
            visible: page.rulesLive && page.validPort(page.portNum)
            icon: "plus"
            title: qsTr("Allow %1/%2").arg(page.portNum.trim()).arg(page.portProto.toUpperCase())
            sub: qsTr("Let in on zone %1 · asks for your password").arg(page.zone)

            Row {   // a hidden control takes no room in the row (batch 4)
                SetButton {
                    text: qsTr("Allow")
                    doneText: page.ruleOk ? qsTr("Done") : qsTr("Allow")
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
                   : page.ruleOk ? qsTr("Done") : page.ruleCode === 5 ? qsTr("Saved, not applied") : qsTr("Not changed")
            sub: ruleWrite.running ? page.pendingWhat : page.ruleNote
        }
    }

    SetCard {
        heading: qsTr("Listening on this computer")
        tone: page.tone
        note: qsTr("Programs that wait for connections, and who can reach each one on the networks you are on now. Read from the system, no password.")

        SetRow {
            icon: "net"
            title: page.lisState === "failed" ? page.listenError
                   : !page.lisGood ? qsTr("Checking…")
                   : page.lisFwUnknown ? qsTr("It could not be checked whether the firewall is running")
                   : page.fwOff ? qsTr("The firewall is not running, so nothing is blocked")
                   : page.listen.ok ? qsTr("Only expected programs can be reached")
                   : page.plural(page.listen.findings, qsTr("1 needs a look"), qsTr("%1 need a look"))
            sub: !page.lisGood ? ""
                 : page.lisFwUnknown ? qsTr("%1 wait for connections from outside · %2 on this computer only").arg(page.openCount).arg(page.localCount)
                 : page.fwOff ? qsTr("firewalld is %1 · open to every network you join").arg(page.listen.firewall.state)

                 : qsTr("%1 reachable from outside · %2 on this computer only").arg(
                       page.openCount).arg(page.localCount)
            chip: !page.lisGood ? "" : page.lisFwUnknown ? qsTr("Not known") : page.fwOff ? qsTr("Firewall off")
                  : (page.listen.ok ? qsTr("Clean") : qsTr("Check"))
            chipTone: page.fwOff ? "hot" : page.listen.ok ? "ok" : "warn"
            SetButton {
                text: qsTr("Check again")
                icon: "refresh"
                small: true
                ghost: true
                tone: page.tone
                busy: listenProc.running
                doneText: page.lisGood ? qsTr("Done") : qsTr("Check again")
                onClicked: { page.lisState = page.again(page.lisState); listenProc.running = true; }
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
                    chip: page.lisFwUnknown && lw.modelData.verdict !== "local" && lw.modelData.verdict !== "tailnet-only" ? qsTr("Not known")
                          : lw.modelData.verdict === "unexpected" ? qsTr("Unexpected")
                          : lw.modelData.verdict === "too-open" ? qsTr("Too open")
                          : lw.modelData.verdict === "blocked" ? qsTr("Blocked")
                          : lw.modelData.verdict === "local" ? qsTr("Local")
                          : lw.modelData.verdict === "tailnet-only" ? qsTr("Your devices") : qsTr("Expected")
                    chipTone: page.lisFwUnknown && lw.modelData.verdict !== "local" && lw.modelData.verdict !== "tailnet-only" ? "dim"
                              : lw.modelData.verdict === "unexpected" || lw.modelData.verdict === "too-open" ? "hot"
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
            visible: page.localCount > 0
            icon: "lock"
            title: page.showLocal ? qsTr("Hide programs only this computer can reach")
                                  : page.plural(page.localCount, qsTr("Show 1 program only this computer can reach"), qsTr("Show %1 programs only this computer can reach"))
            sub: qsTr("They listen on 127.0.0.1 or ::1: nothing from outside can connect to them")
            SetSwitch {
                checked: page.showLocal
                onToggled: page.showLocal = !page.showLocal
            }
        }

        SetRow {
            visible: page.lisGood
            icon: "doc"
            title: qsTr("Expected programs")
            sub: qsTr("Built-in system services, plus /etc/nyxus/listeners.allow and ~/.config/nyxus/listeners.allow for your own. One line each: protocol, port, name, where it may be reached.")
        }
    }
}
