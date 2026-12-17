pragma ComponentBehavior: Bound
// Nyxus Suxyn — Settings ▸ Privacy & security ▸ Security.
//
// Product pass 2026-08-26: group by TASK (sign-in, this disk, firmware,
// who may reach the machine, scan) not by helper filename. HEMERA scan
// and the four nyxus-secure switches stay the live apply paths. Secure
// Boot / TPM / LUKS are reports. Fingerprint and Howdy are reports —
// there is no glass enrol UI (TRK-3129 / TRK-3117). Lock now is
// nyxus-lock-guard, the same command the shelf menu uses. Idle lock delay is
// Settings ▸ Keep awake (`power.lock_secs`); the shell timer calls the same
// guard, so there is no second lock implementation.
//
// Ships from shell/ only (QS_SRC).
//
// sec-ids (Q-032, 2026-12-04) · ENDPOINT PROTECTION. Cerberus (the owner's own endpoint
// protection; display name of the jeTT daemon) is shown READ-ONLY: whether its daemon and its
// alert bridge are running, since when, and how often they restarted, from `systemctl show`
// (a read, no password). There is no start / stop / setting here on purpose: the owner starts
// it himself, and nothing in the shell may change it (Services and Logs leave it out for the
// same reason).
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

    title: qsTr("Security")
    blurb: qsTr("Lock the screen, see what the firmware reports and what may reach this computer.")

    readonly property color iceOn: Theme.mxBleed ? Theme.mbW : Theme.litState[5]
    readonly property color iceHair: Theme.mxBleed ? Theme.mbA(0.08) : Theme.seamInk

    property var posture: ({})
    property var hemera: ({})
    property var vault: []
    property var history: []
    property int vaultShown: 8           // long lists open a page at a time
    property int historyShown: 8
    property bool hemeraPresent: false
    property string applySpec: ""
    property string vaultAction: ""
    property string vaultId: ""
    property string lastNote: ""
    property string fpState: ""
    property string fpNote: ""
    property string howdyState: ""

    readonly property var ringNames: [
        { id: "firewall",   label: qsTr("Firewall") },
        { id: "apparmor",   label: qsTr("System Shield") },
        { id: "snapshots",  label: qsTr("Restore points") },
        { id: "updates",    label: qsTr("Updates") },
        { id: "scan",       label: qsTr("Recent scan") },
        { id: "quarantine", label: qsTr("Quarantine") }
    ]

    readonly property var ringOn: {
        var d = page.posture;
        var h = page.hemera;
        var v = {};
        // counted on only when it is set on AND a firewall service runs (the Firewall page's rule)
        v.firewall = d.fw === "on" && d.fwRunning === true;
        v.apparmor = d.aa === "on" || d.aaSys === "Y";
        v.snapshots = d.snapKnown === "1" && d.snapLatest !== "";
        var days = d.upgradeDays === "" ? NaN : Number(d.upgradeDays);
        v.updates = !isNaN(days) && days <= 14;
        var sdays = h.scanDays;
        v.scan = (typeof sdays === "number" && sdays <= 14);
        v.quarantine = Number(h.awaiting || 0) === 0 && page.hemeraPresent;
        return v;
    }

    readonly property int ringStanding: {
        var n = 0;
        var v = page.ringOn;
        for (var i = 0; i < page.ringNames.length; ++i)
            if (v[page.ringNames[i].id])
                ++n;
        return n;
    }

    readonly property int ringTotal: page.ringNames.length

    readonly property string sbCaption: {
        if (page.posture.efi !== "1")
            return qsTr("This firmware has no EFI variables to read");
        if (page.posture.sb === "1")
            return qsTr("The firmware reports Secure Boot is on");
        if (page.posture.sb === "0")
            return qsTr("The firmware reports Secure Boot is off");
        return qsTr("Could not read the SecureBoot variable");
    }

    function refresh() {
        postureProc.running = true;
        hemeraProc.running = true;
        vaultProc.running = true;
        histProc.running = true;
        signinProc.running = true;
    }

    function applySecure(spec) {
        page.applySpec = spec;
        page.lastNote = "";
        // TRK-3435: pkexec resolves the program through the caller's PATH.
        secureApply.command = ["env", page.rootPath,
                               "/usr/bin/pkexec", "nyxus-secure", "apply"].concat(String(spec).split(" "));      // one ask for one change or several (the walk-through)
        secureApply.running = true;
    }

    function doVault(act, id) {
        page.vaultAction = act;
        page.vaultId = id;
        vaultDo.command = ["env", page.execPath,   // TRK-3435
                           "nyxus-hemera", "vault", act, id];
        vaultDo.running = true;
    }

    // Re-read when the Settings window is shown again, so nothing here is
    // a stale answer from before the setting changed elsewhere.
    onReshown: {
        page.refresh();
        idsProc.running = true;
    }

    Component.onCompleted: { page.refresh(); idsProc.running = true; }

    // ── Cerberus, read-only (sec-ids) ─────────────────────────────────
    readonly property var idsUnits: [
        { unit: "jett-daemon.service", title: qsTr("Protection engine") },
        { unit: "jett-alert-bridge.service", title: qsTr("Alerts") }
    ]
    property var ids: ({})              // unit -> { active, sub, since, restarts, known }
    property bool idsRead: false
    property bool idsAsked: false      // the button shows Working/Done only for a check the owner asked for
    readonly property bool idsGreen: page.idsRead && page.idsUnits.every(function (u) {
        var s = page.ids[u.unit]; return s && s.active === "active"; })
    readonly property bool idsInstalled: page.idsRead && page.idsUnits.some(function (u) {
        var s = page.ids[u.unit]; return s && s.known; })
    function idsSub(u) {
        var s = page.ids[u.unit];
        if (!s || !s.known) return qsTr("Not installed");
        if (s.active !== "active") return qsTr("Not running (%1)").arg(s.sub || s.active);
        var bits = [qsTr("Running")];
        if (s.since !== "") bits.push(qsTr("since %1").arg(s.since));
        bits.push(Number(s.restarts) === 0 ? qsTr("no restarts") : qsTr("%1 restarts").arg(s.restarts));
        return bits.join(" · ");
    }
    Process {
        id: idsProc
        command: ["systemctl", "show", "--no-pager", "-p", "Id", "-p", "LoadState", "-p", "ActiveState", "-p", "SubState",
                  "-p", "ActiveEnterTimestamp", "-p", "NRestarts", "jett-daemon.service", "jett-alert-bridge.service"]
        stdout: StdioCollector {
            onStreamFinished: {
                var out = {}, cur = {};
                var lines = String(text || "").split("\n").concat([""]);
                for (var i = 0; i < lines.length; ++i) {
                    var l = lines[i];
                    if (l.trim() === "") {
                        if (cur.Id) out[cur.Id] = { known: cur.LoadState === "loaded", active: cur.ActiveState || "",
                                                    sub: cur.SubState || "", restarts: cur.NRestarts || "0",
                                                    since: (cur.ActiveEnterTimestamp || "").replace(/^\w+ /, "").replace(/ [A-Z]+$/, "") };
                        cur = {};
                        continue;
                    }
                    var eq = l.indexOf("=");
                    if (eq > 0) cur[l.slice(0, eq)] = l.slice(eq + 1);
                }
                page.ids = out;
                page.idsRead = true;
            }
        }
    }

    Process {
        id: postureProc
        running: false
        command: ["sh", "-c",
            'PATH="${NYXUS_BIN_DIR:-/usr/local/bin}:$PATH"\n'   // TRK-3435
          + 'emit() { printf "%s\\t%s\\n" "$1" "$2"; }\n'
          + 'if command -v nyxus-secure >/dev/null 2>&1; then\n'
          + '  nyxus-secure status 2>/dev/null | while IFS= read -r ln; do\n'
          + '    k=${ln%%=*}; v=${ln#*=}; emit "sec.$k" "$v"; done\n'
          + 'else emit sec.missing 1; fi\n'
          + 'emit fw.firewalld "$(systemctl is-active firewalld 2>/dev/null)"\n'
          + 'emit fw.ufw "$(systemctl is-active ufw 2>/dev/null)"\n'
          + 'aa=/sys/module/apparmor/parameters/enabled\n'
          + 'if [ -r "$aa" ]; then emit aa.sysfs "$(tr -d "\\n" < "$aa")"; else emit aa.sysfs n; fi\n'
          + 'if command -v snapper >/dev/null 2>&1; then\n'
          + '  out=$(snapper --no-headers -c root list --columns number,date 2>/dev/null) || out=""\n'
          + '  if [ -n "$out" ]; then\n'
          + '    emit snap.known 1\n'
          + '    last=$(printf "%s\\n" "$out" | grep -E -- "-" | tail -1)\n'
          + '    emit snap.latest "$last"\n'
          + '  else emit snap.known 0; emit snap.latest ""; fi\n'
          + 'else emit snap.known 0; emit snap.latest ""; fi\n'
          + 'up=$(grep -E "starting full system upgrade" /var/log/pacman.log 2>/dev/null | tail -1)\n'
          + 'emit upgrade.line "$up"\n'
          + 'if [ -d /sys/class/tpm/tpm0 ]; then emit tpm 1; else emit tpm 0; fi\n'
          + 'if [ -d /sys/firmware/efi ]; then emit efi 1; else emit efi 0; fi\n'
          + 'luks=$(lsblk -o FSTYPE -n 2>/dev/null | grep -c crypto_LUKS || true)\n'
          + 'emit luks "$luks"\n'
          + 'if [ -r /sys/firmware/efi/efivars/SecureBoot-8be4df61-93ca-11d2-aa0d-00e098032b8c ]; then\n'
          + '  sb=$(od -An -t u1 /sys/firmware/efi/efivars/SecureBoot-8be4df61-93ca-11d2-aa0d-00e098032b8c 2>/dev/null | awk "{print \\$NF}")\n'
          + '  emit sb "$sb"\n'
          + 'else emit sb ""; fi\n'
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                var d = {
                    fw: "off", aa: "off", dns: "off", mac: "off",
                    aaSys: "n", snapKnown: "0", snapLatest: "",
                    upgradeDays: "", tpm: "0", efi: "0", luks: "0", sb: "", fwRunning: false
                };
                var lines = String(this.text).split("\n");
                for (var i = 0; i < lines.length; ++i) {
                    var t = lines[i].indexOf("\t");
                    if (t < 0) continue;
                    var k = lines[i].slice(0, t);
                    var v = lines[i].slice(t + 1);
                    if (k === "sec.firewall") d.fw = v;
                    else if (k === "sec.apparmor") d.aa = v;
                    else if (k === "sec.dns") d.dns = v;
                    else if (k === "sec.macrandom") d.mac = v;
                    else if (k === "aa.sysfs") d.aaSys = v;
                    else if ((k === "fw.firewalld" || k === "fw.ufw") && v.trim() === "active") d.fwRunning = true;
                    else if (k === "snap.known") d.snapKnown = v;
                    else if (k === "snap.latest") d.snapLatest = v;
                    else if (k === "tpm") d.tpm = v;
                    else if (k === "efi") d.efi = v;
                    else if (k === "luks") d.luks = v;
                    else if (k === "sb") d.sb = v;
                    else if (k === "upgrade.line") {
                        var m = v.match(/^\[([^\]]+)\]/);
                        if (m) {
                            var ts = Date.parse(m[1].slice(0, 19));
                            if (!isNaN(ts))
                                d.upgradeDays = String(Math.max(0,
                                    Math.floor((Date.now() - ts) / 86400000)));
                        }
                    }
                }
                page.posture = d;
            }
        }
    }

    Process {
        id: signinProc
        running: false
        command: ["sh", "-c",
            'emit() { printf "%s\\t%s\\n" "$1" "$2"; }\n'
          + 'u=$(id -un 2>/dev/null)\n'
          + 'if ! command -v fprintd-list >/dev/null 2>&1; then\n'
          + '  emit fp none; emit fp.note "No fingerprint service on this image"\n'
          + 'else\n'
          + '  out=$(fprintd-list "$u" 2>&1) || true\n'
          + '  low=$(printf "%s" "$out" | tr "A-Z" "a-z")\n'
          + '  if printf "%s" "$low" | grep -q "no devices available\\|did not find"; then\n'
          + '    emit fp noreader; emit fp.note "No fingerprint reader"\n'
          + '  elif printf "%s" "$low" | grep -q "failed to connect\\|no such file"; then\n'
          + '    emit fp none; emit fp.note "Fingerprint service is not running"\n'
          + '  elif printf "%s" "$out" | grep -qE "^[[:space:]]*-[[:space:]]*#"; then\n'
          + '    n=$(printf "%s" "$out" | grep -cE "^[[:space:]]*-[[:space:]]*#")\n'
          + '    emit fp enrolled; emit fp.note "$n enrolled — used at sign-in and lock, not from this page"\n'
          + '  else\n'
          + '    emit fp empty; emit fp.note "Reader present, none enrolled. Enrolment is on the sign-in surface, not here."\n'
          + '  fi\n'
          + 'fi\n'
          + 'if command -v howdy >/dev/null 2>&1; then\n'
          + '  emit howdy present\n'
          + 'else\n'
          + '  emit howdy missing\n'
          + 'fi\n'
        ]
        stdout: StdioCollector {
            onStreamFinished: {
                var fp = "";
                var note = "";
                var howdy = "missing";
                var lines = String(this.text).split("\n");
                for (var i = 0; i < lines.length; ++i) {
                    var t = lines[i].indexOf("\t");
                    if (t < 0) continue;
                    var k = lines[i].slice(0, t);
                    var v = lines[i].slice(t + 1);
                    if (k === "fp") fp = v;
                    else if (k === "fp.note") note = v;
                    else if (k === "howdy") howdy = v;
                }
                page.fpState = fp;
                page.fpNote = note;
                page.howdyState = howdy;
            }
        }
    }

    Process {
        id: hemeraProc
        running: false
        command: ["env", page.execPath, "nyxus-hemera", "status", "--json"]   // TRK-3435
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    page.hemeraPresent = true;
                    var vault = j.vault || {};
                    var last = j.last_scan || {};
                    var sdays = null;
                    var fin = last.finished;
                    if (typeof fin === "number" && fin > 0
                            && (last.result === "clean" || last.result === "partial"
                                || last.result === "findings"))
                        sdays = Math.max(0, Math.floor((Date.now() / 1000 - fin) / 86400));
                    page.hemera = {
                        awaiting: vault.awaiting_decision || 0,
                        scanner: !!j.scanner,
                        defs: (j.definitions || {}),
                        last: last,
                        scanDays: sdays
                    };
                } catch (e) {
                    page.hemeraPresent = false;
                    page.hemera = {};
                }
            }
        }
        onExited: function (code) {
            if (code !== 0) {
                page.hemeraPresent = false;
                page.hemera = {};
            }
        }
    }

    Process {
        id: vaultProc
        running: false
        command: ["env", page.execPath, "nyxus-hemera", "vault", "list", "--json"]   // TRK-3435
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    page.vault = Array.isArray(j) ? j : [];
                } catch (e) {
                    page.vault = [];
                }
            }
        }
        onExited: function (code) {
            if (code !== 0)
                page.vault = [];
        }
    }

    Process {
        id: histProc
        running: false
        command: ["env", page.execPath, "nyxus-hemera", "history", "--json", "--limit", "12"]   // TRK-3435
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    var j = JSON.parse(String(this.text));
                    page.history = Array.isArray(j) ? j : [];
                } catch (e) {
                    page.history = [];
                }
            }
        }
        // an unreadable history is said by its own row (it was also a warning line above the page)
        onExited: function (code) { if (code !== 0) page.history = []; }
    }

    Process {
        id: secureApply
        running: false
        command: ["env", page.rootPath,   // TRK-3435
                  "/usr/bin/pkexec", "nyxus-secure", "apply", page.applySpec]
        onExited: function (code) {
            page.lastOk = code === 0;
            page.lastNote = code === 0
                ? qsTr("Protection updated.")
                : qsTr("Could not change protection. It was cancelled or a tool is missing.");
            if (page.setupPending) page.setupApplied(code === 0);
            page.refresh();
        }
    }

    Process {
        id: scanProc
        running: false
        command: ["env", page.execPath, "nyxus-hemera", "scan", "quick"]   // TRK-3435
        onExited: function (code) {
            page.lastOk = code === 0;
            page.lastNote = code === 0
                ? qsTr("Quick scan finished. Findings, if any, wait in Quarantine.")
                : qsTr("Quick scan did not run. The scanner is missing, or has no virus definitions yet.");
            page.setupAfter = "later";
            page.refresh();
        }
    }

    Process {
        id: defsProc
        running: false
        command: ["env", page.execPath, "nyxus-hemera", "defs", "update", "--consent", "--json"]   // TRK-3435
        onExited: function (code) {
            page.lastOk = code === 0;
            page.lastNote = code === 0
                ? qsTr("Virus definitions updated.")
                : qsTr("The download did not finish. It needs your consent and is about 300 MB.");
            // the walk-through asked for "download, then scan": the scan follows a finished download
            if (code === 0 && page.setupAfter === "defs") scanProc.running = true;
            page.setupAfter = "later";
            page.refresh();
        }
    }

    Process {
        id: vaultDo
        running: false
        command: ["env", page.execPath,   // TRK-3435
                  "nyxus-hemera", "vault", page.vaultAction, page.vaultId]
        onExited: function (code) {
            page.lastOk = code === 0;
            if (code === 0) page.openVault = "";
            page.lastNote = code === 0 ? qsTr("Quarantine updated.") : qsTr("The quarantine action did not complete.");
            page.refresh();
        }
    }

    Process {
        id: lockNow
        running: false
        command: ["env", page.execPath, "nyxus-lock-guard"]   // TRK-3435
        onExited: function (code) {
            if (code !== 0) {
                page.lastOk = false;
                page.lastNote = qsTr("Could not lock (missing or refused).");
            }
        }
    }

    // ══ the page (suxyn batch 4, Direction A) ══════════════════════════
    // The protection state decides the shield: security-high when (nearly) everything is on,
    // security-medium when half or more is, security-low below that. Until those drawings land a
    // name without art falls back to the plain house shield (SetDisc), never the green-check one.
    readonly property bool postureRead: page.posture.fw !== undefined
    readonly property string postureDisc: !page.postureRead ? "security-medium"
        : (page.ringStanding >= page.ringTotal - 1 ? "security-high"
           : (page.ringStanding >= Math.ceil(page.ringTotal / 2) ? "security-medium" : "security-low"))
    readonly property var ringOff: page.ringNames.filter(function (r) { return !page.ringOn[r.id]; })
                                                 .map(function (r) { return r.label.toLowerCase(); })
    readonly property bool fwOn: page.posture.fw === "on"
    // the Firewall page's one rule: set on with no firewall service running is "stopped", not on
    readonly property string fwState: !page.postureRead ? "checking"
        : (!page.fwOn ? "off" : (page.posture.fwRunning === true ? "on" : "stopped"))
    readonly property bool shieldOn: page.posture.aa === "on" || page.posture.aaSys === "Y"
    property bool lastOk: true
    property string openVault: ""
    function plural(n, one, many) { return Number(n) === 1 ? one : many.arg(n); }

    // ══ security-home-1212 · the front page: every protection at a glance, the fix beside it, and a walk-through ══
    // Nothing here starts, stops or changes the endpoint protection engine: its tile and its step only read.
    property bool setupOpen: false
    property bool setupPending: false
    property string setupAfter: "later"        // what follows a finished walk-through: "scan" | "defs" (download, then scan) | "later"
    property string setupProblem: ""
    readonly property bool setupDone: SettingsStore.boolValue("security_setup_done", false)
    readonly property bool defsPresent: (page.hemera.defs || {}).present === true
    readonly property int lockMins: Math.round(Number(Prefs.lockSecs || 0) / 60)
    function busyOn(k) { return secureApply.running && (" " + page.applySpec).indexOf(" " + k + "=") >= 0; }

    // The tiles are built ONCE (this list never changes); what each one says comes from `tileData` and is re-bound in
    // place. A list that changed with every reading would tear all the tiles down and build them again each time.
    readonly property var areaIds: ({ net: ["firewall", "dns", "macrandom"], dev: ["apparmor", "disk", "secboot"],
                                      thr: ["scan", "quarantine", "third"], keep: ["updates", "snapshots", "lock"] })
    // the four rows' captions, and each tile's `what` (what it is for): captions and prose, not controls to search by name
    readonly property var areaNames: ({ net: qsTr("Network"), dev: qsTr("This computer"), thr: qsTr("Threats"), keep: qsTr("Upkeep") })
    readonly property var tileData: {
        var d = page.posture, h = page.hemera, on = page.ringOn;
        var scanLine = !page.hemeraPresent ? qsTr("The scanner is not running")
            : !page.defsPresent ? qsTr("No virus definitions yet")
            : typeof h.scanDays === "number" ? (h.scanDays === 0 ? qsTr("Scanned today") : h.scanDays === 1 ? qsTr("Scanned yesterday") : qsTr("Scanned %1 days ago").arg(h.scanDays))
            : qsTr("Never scanned");
        var upLine = d.upgradeDays === "" ? qsTr("Not known") : Number(d.upgradeDays) === 0 ? qsTr("Updated today")
            : Number(d.upgradeDays) === 1 ? qsTr("Updated yesterday") : qsTr("Updated %1 days ago").arg(d.upgradeDays);
        var net = [
            { id: "firewall", glyph: "shield", title: qsTr("Firewall"), what: qsTr("Blocks connections nobody asked for"),
              state: page.fwState === "on" ? "on" : page.fwState === "stopped" ? "attention" : "off",
              line: page.fwState === "on" ? qsTr("On") : page.fwState === "stopped" ? qsTr("Set on, but not running") : qsTr("Off"),
              link: page.fwState === "on" ? "firewall" : "", action: page.fwState === "on" ? "" : page.fwState === "stopped" ? qsTr("Start") : qsTr("Turn on"),
              busy: page.busyOn("firewall"), run: "firewall=on" },
            { id: "dns", glyph: "globe", title: qsTr("Encrypted DNS"), what: qsTr("Hides which sites you look up"),
              state: d.dns === "on" ? "on" : "idle", line: d.dns === "on" ? qsTr("On") : qsTr("Off · optional"),
              link: "", action: d.dns === "on" ? "" : qsTr("Turn on"), busy: page.busyOn("dns"), run: "dns=on" },
            { id: "macrandom", glyph: "eye", title: qsTr("Address hiding"), what: qsTr("Networks cannot recognise this computer"),
              state: d.mac === "on" ? "on" : "idle", line: d.mac === "on" ? qsTr("On") : qsTr("Off · optional"),
              link: "", action: d.mac === "on" ? "" : qsTr("Turn on"), busy: page.busyOn("macrandom"), run: "macrandom=on" } ];
        var dev = [
            { id: "apparmor", glyph: "lock", title: qsTr("System Shield"), what: qsTr("Keeps an app inside what it needs"),
              state: page.shieldOn ? "on" : "off", line: page.shieldOn ? qsTr("On") : qsTr("Off"),
              link: "", action: page.shieldOn ? "" : qsTr("Turn on"), busy: page.busyOn("apparmor"), run: "apparmor=on" },
            { id: "disk", glyph: "key", title: qsTr("Disk encryption"), what: qsTr("Unreadable without your key if the computer is taken"),
              state: Number(d.luks) > 0 ? "on" : "idle", line: Number(d.luks) > 0 ? qsTr("Encrypted") : qsTr("Not encrypted · chosen when installing"),
              link: "", action: "", busy: false, run: "" },
            { id: "secboot", glyph: "shieldok", title: qsTr("Secure Boot"), what: qsTr("Only signed systems may start this computer"),
              state: d.sb === "1" ? "on" : "idle", line: d.sb === "1" ? qsTr("On") : d.sb === "0" ? qsTr("Off") : qsTr("Not reported"),
              link: "secboot", action: "", busy: false, run: "" } ];
        var thr = [
            { id: "scan", glyph: "search", title: qsTr("Virus scan"), what: qsTr("Looks through downloads and temporary files"),
              state: !page.hemeraPresent ? "idle" : on.scan ? "on" : "attention", line: scanLine,
              link: "", action: !page.hemeraPresent || on.scan ? "" : page.defsPresent ? qsTr("Scan now") : page.idsInstalled ? qsTr("Download") : "",
              busy: scanProc.running || defsProc.running, busyText: scanProc.running ? qsTr("Scanning…") : qsTr("Downloading…"), run: page.defsPresent ? "scan" : "defs" },
            { id: "quarantine", glyph: "box", title: qsTr("Quarantine"), what: qsTr("Where found files are held until you decide"),
              state: !page.hemeraPresent ? "idle" : Number(h.awaiting || 0) === 0 ? "on" : "attention",
              line: !page.hemeraPresent ? qsTr("The scanner is not running") : Number(h.awaiting || 0) === 0 ? qsTr("Empty") : qsTr("%1 waiting for you").arg(h.awaiting),
              link: "", action: "", busy: false, run: "" } ];
        // the third place: the owner's endpoint protection where it is installed, the scanner's definitions where it is not
        if (!page.idsInstalled)
            thr.push({ id: "defs", glyph: "dl", title: qsTr("Virus definitions"), what: qsTr("What the scanner knows to look for"),
                       state: !page.hemeraPresent ? "idle" : page.defsPresent ? "on" : "attention",
                       line: !page.hemeraPresent ? qsTr("The scanner is not running") : page.defsPresent ? qsTr("Present") : qsTr("None yet · about 300 MB"),
                       link: "", action: page.hemeraPresent && !page.defsPresent ? qsTr("Download") : "", busy: defsProc.running, run: "defs" });
        if (page.idsInstalled)
            thr.push({ id: "cerberus", glyph: "shieldok", title: qsTr("Cerberus"), what: qsTr("Only you start it · this page only reads it"),
                       state: page.idsGreen ? "on" : "attention", line: page.idsGreen ? qsTr("Protecting this computer") : qsTr("Not fully running"),
                       link: "", action: "", busy: false, run: "" });
        var keep = [
            { id: "updates", glyph: "dl", title: qsTr("Updates"), what: qsTr("Security fixes arrive with them"),
              state: d.upgradeDays === "" ? "idle" : on.updates ? "on" : "attention", line: upLine, link: "updates", action: "", busy: false, run: "" },
            { id: "snapshots", glyph: "refresh", title: qsTr("Restore points"), what: qsTr("A way back when an update goes wrong"),
              state: d.snapKnown !== "1" ? "idle" : on.snapshots ? "on" : "attention",
              line: d.snapKnown !== "1" ? qsTr("Not readable from here") : d.snapLatest !== "" ? qsTr("Ready") : qsTr("None yet"), link: "backup", action: "", busy: false, run: "" },
            { id: "lock", glyph: "moon", title: qsTr("Screen lock"), what: qsTr("Stops someone at the keyboard"),
              state: page.lockMins > 0 ? "on" : "idle",
              line: page.lockMins > 0 ? page.plural(page.lockMins, qsTr("Locks after 1 minute"), qsTr("Locks after %1 minutes")) : qsTr("Does not lock by itself"),
              link: "idle", action: "", busy: false, run: "" } ];
        var out = {};
        [net, dev, thr, keep].forEach(function (l) { l.forEach(function (t) { out[t.id] = t; }); });
        out.third = out.cerberus !== undefined ? out.cerberus : out.defs;      // the third place under Threats
        return out;
    }
    function runFix(run) {
        if (run === "scan") scanProc.running = true;
        else if (run === "defs") defsProc.running = true;
        else if (run !== "") page.applySecure(run);
    }

    readonly property var setupSteps: {
        var s = [
            { id: "firewall", glyph: "shield", kind: "switch", title: qsTr("Firewall"), now: page.fwState === "on", rec: true,
              why: qsTr("Other computers on a network can try to connect to yours. The firewall refuses the ones nobody asked for, at home and on any Wi-Fi you join."),
              onLine: qsTr("Uninvited connections are refused"), offLine: qsTr("Anything on the network may connect") },
            { id: "apparmor", glyph: "lock", kind: "switch", title: qsTr("System Shield"), now: page.shieldOn, rec: true,
              why: qsTr("Each app is kept inside what it needs. If one is ever broken into, it cannot reach your files or the rest of the system."),
              onLine: qsTr("Apps are kept apart"), offLine: qsTr("A broken app can reach what you can") },
            { id: "dns", glyph: "globe", kind: "switch", optional: true, title: qsTr("Encrypted DNS"), now: page.posture.dns === "on", rec: true,
              why: qsTr("Before a site opens, your computer asks where it lives. Anyone on the network can normally read that question. Encrypting it keeps the list of sites you visit to yourself."),
              onLine: qsTr("Lookups are hidden from the network"), offLine: qsTr("The network can see which sites you look up") },
            { id: "macrandom", glyph: "eye", kind: "switch", optional: true, title: qsTr("Address hiding"), now: page.posture.mac === "on", rec: true,
              why: qsTr("Every Wi-Fi card has a fixed address that shops, airports and cafes can use to recognise you on each visit. Hiding it shows every network a different one. A home router may list this computer as a new device once."),
              onLine: qsTr("Each network sees a different address"), offLine: qsTr("Networks can recognise this computer") } ];
        if (page.hemeraPresent)
            s.push({ id: "scan", glyph: "search", kind: "pick", title: qsTr("Virus scan"), def: page.defsPresent ? "scan" : "later",
                     why: qsTr("The scanner looks through Downloads, the Desktop and temporary files for known bad files. Anything it finds is held in Quarantine until you decide."),
                     options: page.defsPresent
                         ? [ { value: "scan", label: qsTr("Scan when I finish"), more: qsTr("A quick scan, no password needed") },
                             { value: "later", label: qsTr("Not now"), more: qsTr("The weekly check still runs on its own") } ]
                         : [ { value: "defs", label: qsTr("Download virus definitions, then scan"), more: qsTr("About 300 MB, once") },
                             { value: "later", label: qsTr("Not now"), more: qsTr("A scan cannot find anything without them") } ] });
        s.push({ id: "lock", glyph: "moon", kind: "info", title: qsTr("Screen lock"),
                 why: qsTr("A locked screen is what stops someone who is at your keyboard. Nothing is changed in this step."),
                 lines: [ page.lockMins > 0 ? page.plural(page.lockMins, qsTr("The screen locks by itself after 1 minute"), qsTr("The screen locks by itself after %1 minutes"))
                                            : qsTr("The screen does not lock by itself right now"),
                          qsTr("Super+L locks it at once"),
                          page.fpState === "enrolled" ? qsTr("A saved fingerprint unlocks it, or your password") : qsTr("Your password unlocks it") ],
                 link: "idle", linkText: qsTr("Open Keep awake") });
        if (page.idsInstalled)
            s.push({ id: "cerberus", glyph: "shieldok", kind: "info", title: qsTr("Cerberus"),
                     why: qsTr("Your own endpoint protection watches programs and the network for attacks."),
                     lines: [ page.idsGreen ? qsTr("It is running now") : qsTr("It is not fully running now"),
                              qsTr("Only you start it. This set-up never starts, stops or changes it.") ] });
        return s;
    }
    function finishSetup(p) {
        var now = { firewall: page.fwState === "on", apparmor: page.shieldOn, dns: page.posture.dns === "on", macrandom: page.posture.mac === "on" };
        var specs = [];
        for (var k in now)
            if (p[k] !== undefined && p[k] !== now[k]) specs.push(k + "=" + (p[k] ? "on" : "off"));
        page.setupAfter = p.scan !== undefined ? String(p.scan) : "later";
        page.setupProblem = "";
        if (specs.length > 0) {
            console.log("Security set-up: asking for " + specs.join(" ") + " · then " + page.setupAfter);
            page.setupPending = true;
            page.applySecure(specs.join(" "));
        } else {
            console.log("Security set-up: no protection change · then " + page.setupAfter);
            page.setupApplied(true);
        }
    }
    function setupApplied(ok) {
        page.setupPending = false;
        if (!ok) { page.setupProblem = page.lastNote; return; }
        SettingsStore.setValue("security_setup_done", true);
        page.setupOpen = false;
        if (page.setupAfter === "defs") defsProc.running = true;          // a finished download starts the scan
        else if (page.setupAfter === "scan") scanProc.running = true;
        else { page.lastOk = true; page.lastNote = qsTr("Protection is set up."); }
    }

    // ══ settings-hub-1211 · THE HERO (black from the glass) ══
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed; visible: active
        sourceComponent: SetHero {
            art: "shield"; artState: ({ m: page.ringTotal, n: page.postureRead ? page.ringStanding : 0 })
            title: !page.postureRead ? qsTr("Reading this computer's protection") : page.ringStanding === page.ringTotal ? qsTr("Everything is on") : qsTr("%1 of %2 are on").arg(page.ringStanding).arg(page.ringTotal)
            status: !page.postureRead ? qsTr("Reading") : page.ringStanding === page.ringTotal ? qsTr("Protected") : qsTr("Needs attention")
            statusTone: !page.postureRead ? "dim" : page.ringStanding === page.ringTotal ? "ok" : "hot"
            sub: !page.postureRead ? qsTr("Firewall, System Shield, restore points, updates, scan and quarantine") : page.ringOff.length === 0 ? qsTr("Firewall, System Shield, restore points, updates, a recent scan and an empty quarantine") : qsTr("Look at: %1").arg(page.ringOff.join(", "))
            reads: !page.postureRead ? [] : [
                { label: qsTr("Firewall"), value: page.fwState === "on" ? qsTr("On") : page.fwState === "stopped" ? qsTr("Stopped") : qsTr("Off"), hot: page.fwState !== "on", note: page.fwState === "on" ? qsTr("blocking what is uninvited") : page.fwState === "stopped" ? qsTr("set on, but not running") : qsTr("anyone may knock"), go: function () { Bus.openSettings("firewall"); } },
                { label: qsTr("Disk"), value: Number(page.posture.luks) > 0 ? qsTr("Encrypted") : qsTr("Open"), note: Number(page.posture.luks) > 0 ? qsTr("unreadable without the key") : qsTr("chosen when installing") },
                { label: qsTr("Secure Boot"), value: page.posture.sb === "1" ? qsTr("On") : page.posture.sb === "0" ? qsTr("Off") : "", note: page.posture.sb === "1" ? qsTr("only signed systems start") : page.posture.sb === "0" ? qsTr("any system can start") : qsTr("not reported"), go: function () { Bus.openSettings("secboot"); } },
                { label: qsTr("Last scan"), value: typeof page.hemera.scanDays === "number" ? (page.hemera.scanDays === 0 ? qsTr("Today") : String(page.hemera.scanDays)) : "", unit: typeof page.hemera.scanDays === "number" && page.hemera.scanDays > 0 ? (page.hemera.scanDays === 1 ? qsTr("day ago") : qsTr("days ago")) : "", note: !page.hemeraPresent ? qsTr("The scanner is not running") : typeof page.hemera.scanDays === "number" ? (Number(page.hemera.awaiting || 0) > 0 ? qsTr("%1 waiting for you").arg(page.hemera.awaiting) : qsTr("nothing waiting")) : qsTr("No finished scan yet") } ]
            problem: page.lastNote !== "" && !page.lastOk && !page.setupOpen ? page.lastNote : ""      // the walk-through says its own
            note: page.lastNote !== "" && page.lastOk ? page.lastNote : ""
            SetButton { visible: page.postureRead && !page.setupOpen; primary: !page.setupDone; icon: "shield"
                        text: page.setupDone ? qsTr("Run set-up again") : qsTr("Set up protection"); onClicked: page.setupOpen = true }
            SetButton { visible: page.hemeraPresent; text: qsTr("Scan now"); icon: "search"; busy: scanProc.running; busyText: qsTr("Scanning…"); onClicked: scanProc.running = true }
            SetButton { text: qsTr("Firewall"); icon: "shield"; onClicked: Bus.openSettings("firewall") }
            SetButton { text: qsTr("Privacy"); icon: "eye"; onClicked: Bus.openSettings("privacy") }
        }
    }
    // the walk-through, in place of the tiles while it is open
    Loader {
        Layout.fillWidth: true
        active: Theme.mxBleed && page.setupOpen; visible: active
        sourceComponent: SetCard {
            heading: qsTr("Set up protection"); bare: true
            SetSecuritySetup {
                steps: page.setupSteps
                busy: secureApply.running
                problem: page.setupProblem
                onFinished: function (p) { page.finishSetup(p); }
                onClosed: { page.setupOpen = false; page.setupProblem = ""; }
                onLinked: function (key) { Bus.openSettings(key); }
            }
        }
    }
    // every protection at a glance: its state, what it is for, and the fix or the place to change it
    // The tiles fill in over a few frames the first time the page opens. Until all twelve stand, the card keeps its
    // room and stays unseen, so nothing is drawn half-built over the sections below.
    property int tilesBuilt: 0
    readonly property bool glanceReady: page.tilesBuilt >= 12
    Loader {
        Layout.fillWidth: true
        Layout.minimumHeight: page.glanceReady ? 0 : 452
        active: Theme.mxBleed && page.postureRead && !page.setupOpen; visible: active
        sourceComponent: SetCard {
            opacity: page.glanceReady ? 1 : 0
            Behavior on opacity { enabled: !Theme.stillMotion; NumberAnimation { duration: Theme.durHover } }
            heading: qsTr("At a glance"); bare: true
            summary: qsTr("%1 of %2").arg(page.ringStanding).arg(page.ringTotal)
            summaryTone: page.ringStanding === page.ringTotal ? "ok" : "warn"
            // one tile, built once; what it says is re-bound from page.tileData
            Component {
                id: tileC
                SetStateTile {
                    id: tl
                    required property var modelData
                    readonly property var d: page.tileData[String(tl.modelData)] || ({})
                    glyph: tl.d.glyph || "shield"; title: tl.d.title || ""; blurb: tl.d.what || ""; line: tl.d.line || ""
                    state: tl.d.state || "idle"
                    links: (tl.d.link || "") !== "" && (tl.d.action || "") === ""
                    action: tl.d.action || ""; actionBusy: tl.d.busy === true
                    actionBusyText: tl.d.busyText !== undefined ? tl.d.busyText : qsTr("Working…")
                    onActivated: Bus.openSettings(tl.d.link)
                    onActed: page.runFix(tl.d.run)
                    Component.onCompleted: page.tilesBuilt++
                    Component.onDestruction: page.tilesBuilt--
                }
            }
            MbT { Layout.leftMargin: Theme.s3; Layout.topMargin: Theme.s3; px: 10.5; tone: 2; track: 0.14; caps: true; text: page.areaNames.net }
            GridLayout {
                id: g_net
                Layout.fillWidth: true
                columns: Theme.typeScale >= 1.5 ? 1 : g_net.width >= 720 ? 3 : 2; columnSpacing: Theme.s5; rowSpacing: Theme.s4
                Repeater { model: page.areaIds.net; delegate: tileC }
            }
            MbT { Layout.leftMargin: Theme.s3; Layout.topMargin: Theme.s3; px: 10.5; tone: 2; track: 0.14; caps: true; text: page.areaNames.dev }
            GridLayout {
                id: g_dev
                Layout.fillWidth: true
                columns: Theme.typeScale >= 1.5 ? 1 : g_dev.width >= 720 ? 3 : 2; columnSpacing: Theme.s5; rowSpacing: Theme.s4
                Repeater { model: page.areaIds.dev; delegate: tileC }
            }
            MbT { Layout.leftMargin: Theme.s3; Layout.topMargin: Theme.s3; px: 10.5; tone: 2; track: 0.14; caps: true; text: page.areaNames.thr }
            GridLayout {
                id: g_thr
                Layout.fillWidth: true
                columns: Theme.typeScale >= 1.5 ? 1 : g_thr.width >= 720 ? 3 : 2; columnSpacing: Theme.s5; rowSpacing: Theme.s4
                Repeater { model: page.areaIds.thr; delegate: tileC }
            }
            MbT { Layout.leftMargin: Theme.s3; Layout.topMargin: Theme.s3; px: 10.5; tone: 2; track: 0.14; caps: true; text: page.areaNames.keep }
            GridLayout {
                id: g_keep
                Layout.fillWidth: true
                columns: Theme.typeScale >= 1.5 ? 1 : g_keep.width >= 720 ? 3 : 2; columnSpacing: Theme.s5; rowSpacing: Theme.s4
                Repeater { model: page.areaIds.keep; delegate: tileC }
            }
        }
    }
    Loader { active: !Theme.mxBleed; visible: active; Layout.fillWidth: true; Layout.alignment: Qt.AlignTop
        sourceComponent: SetCard {
            heading: qsTr("Protection")
            tone: page.tone

            SetRow {
                disc: page.postureDisc
                icon: "shield"
                implicitHeight: Theme.gramRowHero
                title: !page.postureRead ? qsTr("Reading this computer's protection")
                     : (page.ringStanding === page.ringTotal ? qsTr("Every protection is on")
                        : qsTr("%1 of %2 protections are on").arg(page.ringStanding).arg(page.ringTotal))
                sub: !page.postureRead ? qsTr("Firewall, System Shield, restore points, updates, scan and quarantine")
                     : (page.ringOff.length === 0 ? qsTr("Firewall, System Shield, restore points, updates, a recent scan and an empty quarantine")
                        : qsTr("Needs attention: %1").arg(page.ringOff.join(", ")))
                chip: page.postureRead ? qsTr("%1 of %2").arg(page.ringStanding).arg(page.ringTotal) : ""
                chipTone: page.ringStanding >= page.ringTotal - 1 ? "ok" : (page.ringStanding >= Math.ceil(page.ringTotal / 2) ? "warn" : "hot")
            }

            // what the last change here did (one row, named by its outcome)
            SetRow {
                visible: page.lastNote !== ""
                icon: page.lastOk ? "check" : "warn"
                title: page.lastOk ? qsTr("Done") : qsTr("Not done")
                sub: page.lastNote
            }
        } }

    SetCard {
        // Optional integration: shown only on a machine where that endpoint-protection daemon is installed
        // (a stranger's install has none, so the card would only say "not installed").
        visible: page.idsInstalled
        heading: qsTr("Endpoint protection")
        tone: page.tone
        SetRow {
            // M-18: shown ONLY where the optional engine's service is actually installed
            // (the owner's machine). A stranger's install never sees "not installed".
            available: page.idsInstalled
            icon: "shieldok"
            title: !page.idsRead ? qsTr("Reading Cerberus")
                 : !page.idsInstalled ? qsTr("Cerberus is not installed")
                 : page.idsGreen ? qsTr("Cerberus is protecting this computer")
                 : qsTr("Cerberus is not fully running")
            sub: !page.idsRead ? "" : !page.idsInstalled ? qsTr("Endpoint protection watches programs and the network for attacks")
                 : page.idsGreen ? qsTr("Watching programs and the network; alerts reach you as notifications")
                 : qsTr("Only you start it: this page only reads its state and never changes it")
            chip: !page.idsRead || !page.idsInstalled ? "" : (page.idsGreen ? qsTr("Healthy") : qsTr("Check"))
            chipTone: page.idsGreen ? "ok" : "warn"
            SetButton {
                small: true; ghost: true; icon: "refresh"
                text: qsTr("Check again")
                busy: idsProc.running && page.idsAsked
                onClicked: { page.idsAsked = true; idsProc.running = true; }
            }
        }
        Repeater {
            model: page.idsInstalled ? page.idsUnits : []
            delegate: SetRow {
                id: iu
                required property var modelData
                icon: (page.ids[iu.modelData.unit] || {}).active === "active" ? "check" : "warn"
                title: iu.modelData.title
                sub: page.idsSub(iu.modelData)
                valueText: iu.modelData.unit
            }
        }
    }

    SetCard {
        heading: qsTr("Sign-in and lock")
        tone: page.tone
        note: qsTr("Lock now is the same as the menu option. Super+L works too. The idle lock delay is in Keep awake.")

        SetRow {
            icon: "lock"
            title: qsTr("Lock the screen")
            sub: qsTr("Anyone at the keyboard needs your password · a fingerprint works on the lock screen")

            SetButton {
                text: qsTr("Lock now")
                tone: page.tone
                busy: lockNow.running
                onClicked: lockNow.running = true
            }
        }

        SetRow {
            icon: "brush"
            title: qsTr("Lock screen look")
            sub: qsTr("Earth, moon, notifications and media keys while locked")
            navigates: true
            onActivated: Bus.openSettings("screenlock")
        }

        SetRow {
            icon: "moon"
            title: qsTr("Keep awake")
            sub: qsTr("Screensaver and lock delays")
            navigates: true
            onActivated: Bus.openSettings("idle")
        }

        SetRow {
            icon: "key"
            title: qsTr("Fingerprint")
            sub: page.fpNote !== "" ? page.fpNote : qsTr("Checking this computer…")
            valueText: page.fpState === "enrolled" ? qsTr("Enrolled")
                     : (page.fpState === "empty" ? qsTr("None")
                     : (page.fpState === "noreader" ? qsTr("No reader")
                     : (page.fpState === "" ? "" : qsTr("No service"))))
        }

        SetRow {
            icon: "user"
            title: qsTr("Face")
            sub: page.howdyState === "present"
                 ? qsTr("Installed, but not used at sign-in")
                 : qsTr("Your password, or a saved fingerprint, signs you in")
            valueText: page.howdyState === "present" ? qsTr("Installed") : qsTr("Not available")
        }

        SetRow {
            icon: "user"
            title: qsTr("Your account")
            sub: qsTr("Who is signed in · change your password there")
            navigates: true
            onActivated: Bus.openSettings("account")
        }
    }

    SetCard {
        heading: qsTr("This disk")
        tone: page.tone
        note: qsTr("Disk encryption is set when the system is installed, so it is shown here but cannot be switched.")

        SetRow {
            icon: "key"
            title: qsTr("Encryption")
            sub: Number(page.posture.luks) > 0
                 ? page.plural(page.posture.luks, qsTr("1 encrypted volume"), qsTr("%1 encrypted volumes"))
                 : qsTr("No encrypted volumes on this computer")
            valueText: !page.postureRead ? "" : (Number(page.posture.luks) > 0 ? qsTr("On") : qsTr("Off"))
        }

        SetRow {
            icon: "chip"
            title: qsTr("TPM")
            sub: page.posture.tpm === "1"
                 ? qsTr("A security chip is present · keys are not added from here")
                 : qsTr("No security chip found")
            valueText: !page.postureRead ? "" : (page.posture.tpm === "1" ? qsTr("Present") : qsTr("Not found"))
        }

        SetRow {
            icon: "disk"
            title: qsTr("Storage")
            sub: qsTr("Disks, mounts, and what is encrypted")
            navigates: true
            onActivated: Bus.openSettings("storage")
        }
    }

    SetCard {
        heading: qsTr("Firmware")
        tone: page.tone
        note: qsTr("Turning Secure Boot on or off, and adding keys, is done in the firmware setup screen, not here.")

        SetRow {
            disc: page.posture.sb === "1" ? "security-high" : (page.posture.sb === "0" ? "security-low" : "security-medium")
            icon: "shield"
            title: qsTr("Secure Boot")
            sub: page.sbCaption
            valueText: page.posture.sb === "1" ? qsTr("On")
                     : (page.posture.sb === "0" ? qsTr("Off") : "")
        }

        SetRow {
            icon: "chip"
            title: qsTr("Firmware")
            sub: page.posture.efi === "1"
                 ? qsTr("The firmware settings can be read")
                 : qsTr("Older firmware · no Secure Boot setting")
            valueText: !page.postureRead ? "" : (page.posture.efi === "1" ? qsTr("UEFI") : qsTr("Not UEFI"))
        }

        SetRow {
            icon: "chip"
            title: qsTr("Full firmware report")
            sub: qsTr("The same facts on their own page")
            navigates: true
            onActivated: Bus.openSettings("secboot")
        }
    }

    SetCard {
        heading: qsTr("Who may reach this machine")
        tone: page.tone
        note: qsTr("The same four switches as first-run Protection. Firewall and System Shield come on from the installer. Encrypted DNS and address hiding stay optional. Changes ask for your password.")

        // Turning a protection OFF asks twice (danger), the same row and button the Firewall page has;
        // turning it on is one tap. (Here it was a plain switch, there a status row plus an action row.)
        SetRow {
            disc: page.fwState === "on" ? "security-high" : (page.fwState === "off" ? "security-low" : "security-medium")
            icon: "shield"
            title: qsTr("Firewall")
            sub: page.fwState === "checking" ? qsTr("Checking…")
                 : page.fwState === "on" ? qsTr("On · blocking unwanted connections")
                 : page.fwState === "stopped" ? qsTr("Set to on, but no firewall service is running · nothing is being blocked")
                 : qsTr("Off · connections from outside are allowed")

            Row {   // a hidden control takes no room in the row (batch 4)
                SetButton {
                    visible: page.postureRead
                    text: page.fwState === "on" ? qsTr("Turn off") : (page.fwState === "stopped" ? qsTr("Start") : qsTr("Turn on"))
                    danger: page.fwState === "on"
                    confirmText: qsTr("Click again · connections from outside open")
                    tone: page.tone
                    busy: secureApply.running && page.applySpec.indexOf("firewall=") === 0
                    onClicked: page.applySecure("firewall=" + (page.fwState === "on" ? "off" : "on"))
                }
            }
        }

        SetRow {
            disc: !page.postureRead ? "security-medium" : (page.shieldOn ? "security-high" : "security-low")
            icon: "shield"
            title: qsTr("System Shield")
            sub: page.shieldOn ? qsTr("On · keeps a compromised app from reaching the rest of the system")
                               : qsTr("Off · a compromised app could reach the rest of the system")

            Row {   // a hidden control takes no room in the row (batch 4)
                SetButton {
                    visible: page.postureRead
                    text: page.shieldOn ? qsTr("Turn off") : qsTr("Turn on")
                    danger: page.shieldOn
                    confirmText: qsTr("Click again · apps are no longer kept apart")
                    tone: page.tone
                    busy: secureApply.running && page.applySpec.indexOf("apparmor=") === 0
                    onClicked: page.applySecure("apparmor=" + (page.shieldOn ? "off" : "on"))
                }
            }
        }

        SetRow {
            icon: "globe"
            title: qsTr("Encrypted DNS")
            sub: qsTr("Website lookups are encrypted · optional")

            SetSwitch {
                tone: page.tone
                checked: page.posture.dns === "on"
                pending: secureApply.running && page.applySpec.indexOf("dns=") === 0
                onToggled: function (v) { page.applySecure("dns=" + (v ? "on" : "off")); }
            }
        }

        SetRow {
            icon: "eye-off"
            title: qsTr("Address hiding")
            sub: qsTr("Networks you pass cannot recognise this computer · optional")

            SetSwitch {
                tone: page.tone
                checked: page.posture.mac === "on"
                pending: secureApply.running && page.applySpec.indexOf("macrandom=") === 0
                onToggled: function (v) { page.applySecure("macrandom=" + (v ? "on" : "off")); }
            }
        }

        SetRow {
            icon: "shield"
            title: qsTr("Firewall rules")
            sub: qsTr("What is allowed in, on the Firewall page")
            navigates: true
            onActivated: Bus.openSettings("firewall")
        }
    }

    SetCard {
        heading: qsTr("Scan and quarantine")
        tone: page.tone
        note: page.hemeraPresent
              ? qsTr("HEMERA scans when you ask, plus a weekly check. It does not watch files all the time. Isolated findings wait here until you Restore, Delete or Keep them.")
              : qsTr("The scanner did not answer. Sign-in and firmware above still work.")

        // without the scanner, one status row says so (it was a row with nothing in it)
        SetRow {
            visible: !page.hemeraPresent
            icon: "search"
            title: qsTr("Scanner")
            sub: qsTr("Not running · scanning, definitions and the quarantine need it")
            valueText: qsTr("Not running")
        }

        SetRow {
            visible: page.hemeraPresent
            icon: "search"
            title: qsTr("Quick scan")
            sub: qsTr("Checks Downloads, Desktop and temporary files · findings go to Quarantine")

            SetButton {
                text: qsTr("Scan now")
                tone: page.tone
                busy: scanProc.running
                busyText: qsTr("Scanning…")
                onClicked: scanProc.running = true
            }
        }

        SetRow {
            visible: page.hemeraPresent
            icon: "history"
            title: qsTr("Last scan")
            sub: {
                var last = page.hemera.last || {};
                if (page.hemera.scanDays === null || page.hemera.scanDays === undefined)
                    return qsTr("No finished scan recorded · the weekly check runs on its own");
                var r = last.result || "";
                if (r === "clean") return qsTr("Nothing was found");
                if (r === "findings") return qsTr("Something was found · it waits in Quarantine below");
                if (r === "partial") return qsTr("Finished part of the way");
                return qsTr("Finished");
            }
            valueText: {
                var d = page.hemera.scanDays;
                if (d === null || d === undefined)
                    return qsTr("None");
                if (Number(d) === 0)
                    return qsTr("Today");
                return page.plural(d, qsTr("1 day ago"), qsTr("%1 days ago"));
            }
        }

        SetRow {
            visible: page.hemeraPresent
            icon: "dl"
            title: qsTr("Virus definitions")
            sub: {
                var d = page.hemera.defs || {};
                if (d.present)
                    return d.note || qsTr("Definitions are present");
                return qsTr("None yet · a scan cannot find anything without them. About 300 MB, asked once");
            }

            SetButton {
                text: (page.hemera.defs || {}).present ? qsTr("Update") : qsTr("Download")
                tone: page.tone
                busy: defsProc.running
                onClicked: defsProc.running = true
            }
        }

        SetRow {
            visible: page.hemeraPresent && page.vault.length === 0
            icon: "box"
            title: qsTr("Quarantine")
            sub: qsTr("Empty · a finding waits here until you Restore, Delete or Keep it")
        }

        // one row per finding; opening it shows its three actions, one row each
        Repeater {
            model: page.vault.slice(0, page.vaultShown)
            delegate: ColumnLayout {
                id: vt
                required property var modelData
                readonly property string vid: String(vt.modelData.id)
                readonly property bool open: page.openVault === vt.vid
                Layout.fillWidth: true
                spacing: Theme.s2

                SetRow {
                    icon: "warn"
                    title: String(vt.modelData.origin || vt.modelData.id || qsTr("Finding"))
                    sub: String(vt.modelData.signature || "")
                    valueText: { var t = String(vt.modelData.state || qsTr("held")); return t.charAt(0).toUpperCase() + t.substring(1); }
                    navigates: true
                    onActivated: page.openVault = vt.open ? "" : vt.vid
                }
                // (built only while this finding is open: with 245 findings the three hidden rows each made ~1000 rows, and
                // this page took 1 GB of memory and then the shell with it; measured 12-11, settings-hub-1211)
                Loader { Layout.fillWidth: true; active: vt.open; visible: active; sourceComponent: ColumnLayout {
                spacing: Theme.s2
                SetRow {
                    icon: "undo"
                    title: qsTr("Restore it")
                    sub: qsTr("Puts the file back where it was found")
                    SetButton { text: qsTr("Restore"); tone: page.tone; onClicked: page.doVault("restore", vt.vid) }
                }
                SetRow {
                    icon: "box"
                    title: qsTr("Keep it here")
                    sub: qsTr("Leaves it isolated and stops asking")
                    SetButton { text: qsTr("Keep"); tone: page.tone; onClicked: page.doVault("keep", vt.vid) }
                }
                SetRow {
                    icon: "trash"
                    title: qsTr("Delete it")
                    sub: qsTr("Removes the file for good")
                    SetButton {
                        text: qsTr("Delete")
                        danger: true
                        confirmText: qsTr("Delete this file for good")
                        tone: page.tone
                        onClicked: page.doVault("delete", vt.vid)
                    }
                }
                } }
            }
        }
        SetRow {
            visible: page.vault.length > page.vaultShown
            icon: "list"
            title: qsTr("Show %1 more").arg(Math.min(20, page.vault.length - page.vaultShown))
            sub: qsTr("%1 of %2 shown").arg(Math.min(page.vaultShown, page.vault.length)).arg(page.vault.length)
            navigates: true
            onActivated: page.vaultShown += 20
        }
    }

    SetCard {
        heading: qsTr("Protection history")
        tone: page.tone
        note: qsTr("Every scan and every decision, newest first")

        SetRow {
            visible: page.history.length === 0
            icon: "history"
            title: page.hemeraPresent ? qsTr("Nothing has happened yet") : qsTr("History not available")
            sub: page.hemeraPresent ? qsTr("Scans and decisions are listed here, newest first")
                                    : qsTr("The scanner keeps it, and it did not answer")
        }

        Repeater {
            model: page.history.slice(0, page.historyShown)
            delegate: SetRow {
                required property var modelData
                icon: "history"
                title: { var t = String(modelData.event || qsTr("Event")).replace(/_/g, " ").toLowerCase(); return t.charAt(0).toUpperCase() + t.substring(1); }
                sub: String(modelData.origin || modelData.kind || modelData.reason || "")
                valueText: {
                    var ts = Number(modelData.ts || 0);
                    if (ts <= 0) return "";
                    return Qt.formatDateTime(new Date(ts * 1000), ("d MMM yyyy, " + Prefs.timeFmt));
                }
            }
        }
        SetRow {
            visible: page.history.length > page.historyShown
            icon: "list"
            title: qsTr("Show %1 more").arg(Math.min(20, page.history.length - page.historyShown))
            sub: qsTr("%1 of %2 shown").arg(Math.min(page.historyShown, page.history.length)).arg(page.history.length)
            navigates: true
            onActivated: page.historyShown += 20
        }
    }
}
