pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ Privacy & Security ▸ Firewall.
// Status from nyxus-secure; toggle via pkexec apply. Same engine as HEMERA
// and the wizard. No terminal, no GTK dump.
//
// TRK-4300 (item 18) · ALLOWED SERVICES AND PORTS. nyxus-secure only turns
// the whole firewall on or off; opening one port used to need a terminal.
// The rules card reads firewalld directly (read-only `firewall-cmd` queries
// need no password) and writes through `pkexec /usr/bin/firewall-cmd
// --permanent …` followed by `--reload`. The absolute path matters: it is
// what com.nyxus.firewall.policy is annotated with, and that action is
// auth_admin_keep, so the add and the reload ask for the password once.
// Every pkexec is bounded by `timeout -k 5 60` (HardwareCaps.qml ruling,
// 2026-11-18): an unanswered prompt gives up after a minute with exit 124.
// After every write the lists are read back from firewalld, never assumed.
// Lists are read from the zone XML file, not from firewall-cmd: here every
// zone-settings query needs a password under firewalld's polkit policy, and
// a page load must never prompt (see readLists()).
// ufw and bare nft are NOT driven from here — this machine runs firewalld;
// on any other backend the card says so instead of pretending.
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
    title: qsTr("Firewall")
    blurb: qsTr("Unsolicited inbound stays out unless you opt out.")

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

    readonly property bool firewalldLive: page.backend === "firewalld" && page.hasFirewallCmd

    function reload() { st.running = true; }
    // Re-read when the Settings window is shown again, so nothing here is
    // a stale answer from before the setting changed elsewhere.
    onReshown: {
        page.reload();
        backendProbe.running = true;
    }

    Component.onCompleted: {
        page.reload();
        backendProbe.running = true;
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

    // One change = `--permanent <flag>` then `--reload`. `flag` is a single
    // argv element such as `--add-service=ssh`; nothing crosses a shell.
    function change(flag, what) {
        if (ruleWrite.running || ruleReload.running || page.zone === "")
            return;
        page.pendingWhat = what;
        page.ruleNote = "";
        ruleWrite.command = ["env", page.execPath, "timeout", "-k", "5", "60",
                             "pkexec", "/usr/bin/firewall-cmd", "--permanent",
                             "--zone=" + page.zone, flag];
        ruleWrite.running = true;
    }

    function failText(code, err) {
        if (code === 124 || code === 137)
            return qsTr("No answer to the password prompt within a minute, so nothing was changed.");
        if (code === 126 || code === 127)
            return qsTr("The password prompt was cancelled or refused, so nothing was changed.");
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
        command: ["env", page.execPath,   // TRK-3435
                  "pkexec", "nyxus-secure", "apply", page.applySpec]
        onExited: function (code) {
            page.lastNote = code === 0 ? qsTr("Firewall updated.") : qsTr("Could not change the firewall.");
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
        onExited: function (code) { page.track(code, qsTr("Could not read the firewall rules.")); }
    }

    Process {
        id: svcProc
        running: false
        command: ["firewall-cmd", "--get-services"]
        stdout: StdioCollector {
            onStreamFinished: page.allServices = page.splitWords(this.text).sort()
        }
        onExited: function (code) { page.track(code, qsTr("Could not read the firewall's list of services.")); }
    }

    Process {
        id: ruleWrite
        running: false
        stderr: StdioCollector { id: ruleWriteErr }
        onExited: function (code) {
            if (code === 0) {
                ruleReload.command = ["env", page.execPath, "timeout", "-k", "5", "60",
                                      "pkexec", "/usr/bin/firewall-cmd", "--reload"];
                ruleReload.running = true;
            } else {
                page.ruleNote = page.failText(code, String(ruleWriteErr.text || "").trim());
                page.readLists();
            }
        }
    }

    Process {
        id: ruleReload
        running: false
        stderr: StdioCollector { id: ruleReloadErr }
        onExited: function (code) {
            page.ruleNote = code === 0
                ? qsTr("%1 — saved and reloaded. The lists below are read back from firewalld.").arg(page.pendingWhat)
                : qsTr("Saved, but the reload did not run: %1").arg(
                      page.failText(code, String(ruleReloadErr.text || "").trim()));
            page.readLists();
        }
    }

    SetInstGeneric {
        label: qsTr("Firewall")
        status: page.fw === "on" ? qsTr("Protected") : qsTr("Off")
        level: page.fw === "on" ? 0 : 2
        live: page.backend !== "" ? page.backend : qsTr("system firewall")
        readouts: [
            { label: qsTr("State"), value: page.fw === "on" ? qsTr("On") : qsTr("Off"), level: page.fw === "on" ? 0 : 2 },
            { label: qsTr("Zone"), value: page.zone !== "" ? page.zone : (page.defaultZone !== "" ? page.defaultZone : "—") },
            { label: qsTr("Services"), value: page.listsRead ? String(page.services.length) : "—" },
            { label: qsTr("Ports"), value: page.listsRead ? String(page.ports.length) : "—" }
        ]
    }

    SetCard {
        heading: qsTr("Incoming")
        tone: page.tone
        note: page.lastNote !== "" ? page.lastNote
              : qsTr("The system firewall blocks unsolicited inbound connections by default. Changing it may ask for your password; no terminal opens.")

        // TRK-3427: turning the firewall OFF used to be the same plain tap
        // as turning it on — no danger hue, no confirm, on the one control
        // whose off-state opens the machine to unsolicited inbound. The
        // state is stated plainly here; the state CHANGE carries the
        // build's own two-tap danger ladder on the button below.
        SetRow {
            title: qsTr("Firewall")
            sub: page.fw === "on" ? qsTr("Protecting this PC") : qsTr("Off — inbound is open")
            valueText: page.fw === "on" ? qsTr("On") : qsTr("Off")
        }

        SetRow {
            title: page.fw === "on" ? qsTr("Turn the firewall off")
                                    : qsTr("Turn the firewall on")
            sub: page.fw === "on"
                 ? qsTr("Opens this machine to unsolicited inbound connections")
                 : qsTr("Unsolicited inbound stays out")

            SetButton {
                text: page.fw === "on" ? qsTr("Turn off") : qsTr("Turn on")
                danger: page.fw === "on"
                confirmText: qsTr("Click again — inbound opens")
                busy: apply.running
                onClicked: {
                    var spec = "firewall=" + (page.fw === "on" ? "off" : "on");
                    page.applySpec = spec;
                    apply.command = ["env", page.execPath,   // TRK-3435
                                     "pkexec", "nyxus-secure", "apply", spec];
                    apply.running = true;
                }
            }
        }

        SetRow {
            title: qsTr("More protections")
            sub: qsTr("App confinement, encrypted DNS, and MAC randomisation live on Security")
            navigates: true
            onActivated: Bus.openSettings("security")
        }
    }

    SetCard {
        heading: qsTr("Allowed services and ports")
        tone: page.tone
        note: qsTr("Everything not listed here is blocked from outside. Changes are saved permanently and the firewall reloads; it asks for your password once.")

        SetRow {
            glyph: "\uf3ed"
            title: qsTr("Firewall backend")
            sub: !page.probed ? qsTr("Checking…")
                 : (page.firewalldLive ? qsTr("firewalld is running — rules below are its own")
                    : (page.backend === "ufw"
                       ? qsTr("ufw is running. This page only edits firewalld rules.")
                       : (page.hasFirewallCmd
                          ? qsTr("firewalld is not running. Turn the firewall on above to edit rules.")
                          : qsTr("No supported firewall is installed."))))
            valueText: !page.probed ? "" : (page.firewalldLive ? "firewalld" : (page.backend === "ufw" ? "ufw" : qsTr("none")))
        }

        SetRow {
            glyph: "\uf0ac"
            title: qsTr("Zone")
            sub: page.routeDev !== ""
                 ? qsTr("Rules apply per zone. Your internet connection (%1) is in the highlighted zone.").arg(page.routeDev)
                 : qsTr("Rules apply per zone.")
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

        SetIceFace {
            visible: page.firewalldLive && page.listsRead && page.zoneFile === ""
            compact: true
            kicker: qsTr("ZONE")
            caption: qsTr("Could not read the saved rules for this zone")
        }

        SetIceFace {
            visible: page.firewalldLive && page.listsRead && page.zoneTarget === "ACCEPT"
            compact: true
            kicker: qsTr("TRUSTED")
            caption: qsTr("This zone lets every connection in")
            detail: qsTr("Nothing is blocked on its interfaces, so there is nothing to allow here.")
        }

        SetIceFace {
            visible: page.firewalldLive && page.listsRead && page.zoneTarget !== "ACCEPT"
                     && page.zoneFile !== "" && page.shownServices.length === 0 && page.shownPorts.length === 0
            compact: true
            kicker: qsTr("ALLOWED")
            caption: qsTr("Nothing is allowed in this zone")
        }

        Repeater {
            model: page.firewalldLive ? page.shownServices : []
            delegate: SetRow {
                id: svcRow
                required property var modelData
                glyph: "\uf233"
                title: qsTr("Service · %1").arg(String(svcRow.modelData))
                sub: qsTr("Let in from other devices on this zone")

                SetButton {
                    text: qsTr("Remove")
                    danger: true
                    confirmText: String(svcRow.modelData) === "ssh"
                                 ? qsTr("Click again — remote SSH on this zone stops")
                                 : qsTr("Click again to block it")
                    tone: page.tone
                    busy: (ruleWrite.running || ruleReload.running)
                          && page.pendingWhat === qsTr("Removed %1").arg(String(svcRow.modelData))
                    enabled: !ruleWrite.running && !ruleReload.running
                    onClicked: page.change("--remove-service=" + String(svcRow.modelData),
                                           qsTr("Removed %1").arg(String(svcRow.modelData)))
                }
            }
        }

        Repeater {
            model: page.firewalldLive ? page.shownPorts : []
            delegate: SetRow {
                id: portRow
                required property var modelData
                glyph: "\uf796"
                title: qsTr("Port · %1").arg(String(portRow.modelData))
                sub: qsTr("Let in from other devices on this zone")

                SetButton {
                    text: qsTr("Remove")
                    danger: true
                    confirmText: qsTr("Click again to block it")
                    tone: page.tone
                    busy: (ruleWrite.running || ruleReload.running)
                          && page.pendingWhat === qsTr("Removed %1").arg(String(portRow.modelData))
                    enabled: !ruleWrite.running && !ruleReload.running
                    onClicked: page.change("--remove-port=" + String(portRow.modelData),
                                           qsTr("Removed %1").arg(String(portRow.modelData)))
                }
            }
        }

        SetRow {
            glyph: "\uf002"
            title: qsTr("Find a service")
            sub: qsTr("Type part of a name (for example ssh, http, samba), then pick it.")
            available: page.firewalldLive
            unavailableReason: qsTr("Needs firewalld running")

            SetField {
                Layout.fillWidth: false
                implicitWidth: 200
                text: page.svcFilter
                placeholder: qsTr("filter")
                onEdited: function (t) { page.svcFilter = t; }
            }
        }

        SetRow {
            glyph: "\uf067"
            title: qsTr("Allow a service")
            sub: page.svcPick !== ""
                 ? qsTr("%1 will be let in on zone %2").arg(page.svcPick).arg(page.zone)
                 : qsTr("%1 known services match").arg(page.svcMatches.length > 60 ? "60+" : page.svcMatches.length - 1)
            available: page.firewalldLive && page.allServices.length > 0
            unavailableReason: qsTr("Needs firewalld running")

            RowLayout {
                spacing: Theme.s3
                SetChoice {
                    id: drvSvcPick
                    tone: page.tone
                    value: page.svcPick
                    options: page.svcMatches
                    emptyText: qsTr("No match")
                    onChosen: function (v) {
                        page.svcPick = String(v);
                        // Restore the binding a pick cuts (see drvZone).
                        drvSvcPick.value = Qt.binding(function () { return page.svcPick; });
                    }
                }
                SetButton {
                    text: qsTr("Allow")
                    primary: true
                    tone: page.tone
                    busy: (ruleWrite.running || ruleReload.running)
                          && page.pendingWhat === qsTr("Allowed %1").arg(page.svcPick)
                    enabled: page.svcPick !== "" && !ruleWrite.running && !ruleReload.running
                    onClicked: {
                        var s = page.svcPick;
                        page.change("--add-service=" + s, qsTr("Allowed %1").arg(s));
                        page.svcPick = "";
                    }
                }
            }
        }

        SetRow {
            glyph: "\uf796"
            title: qsTr("Allow a port")
            sub: page.portNum === "" ? qsTr("A number from 1 to 65535, or a range like 8000-8010")
                 : (page.validPort(page.portNum)
                    ? qsTr("%1/%2 will be let in on zone %3").arg(page.portNum.trim()).arg(page.portProto).arg(page.zone)
                    : qsTr("That is not a valid port or range"))
            available: page.firewalldLive
            unavailableReason: qsTr("Needs firewalld running")

            RowLayout {
                spacing: Theme.s3
                SetField {
                    Layout.fillWidth: false
                    implicitWidth: 92
                    text: page.portNum
                    placeholder: qsTr("port")
                    numeric: true
                    onEdited: function (t) { page.portNum = t; }
                }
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
                SetButton {
                    text: qsTr("Allow")
                    primary: true
                    tone: page.tone
                    enabled: page.validPort(page.portNum) && !ruleWrite.running && !ruleReload.running
                    onClicked: {
                        var spec = page.portNum.trim() + "/" + page.portProto;
                        page.change("--add-port=" + spec, qsTr("Allowed %1").arg(spec));
                        page.portNum = "";
                    }
                }
            }
        }

        SetIceFace {
            visible: page.ruleNote !== "" || ruleWrite.running || ruleReload.running
            compact: true
            kicker: qsTr("NOTE")
            attention: ruleWrite.running || ruleReload.running
            caption: ruleWrite.running ? qsTr("Waiting for the password prompt…")
                     : (ruleReload.running ? qsTr("Reloading the firewall…") : page.ruleNote)
        }
    }
}
