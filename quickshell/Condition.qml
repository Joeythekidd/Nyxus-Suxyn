pragma ComponentBehavior: Bound
// Nyxus Suxyn — CONDITION. The console half of Settings.
//
// TRK-1804. Owner ruling 2026-08-22, on the question "should Security be its
// own thing": the split that matters is not security-versus-settings, it is
// **watching versus configuring**. The test for any page is *does it change
// without me*.
//
// Security's live half did — a ring, a scan you run, a history you read, and a
// QUEUE OF QUARANTINE DECISIONS waiting on a human. So did Updates, Health and
// Backup. None of those is a value you set, and none of them can reach you from
// a Settings page, because Settings is closed. That queue is the entire
// justification for this surface existing.
//
// What STAYED in Settings, deliberately: the four protection baseline switches,
// Firewall, Privacy and Secure Boot. Those are values you set, and they belong
// where people look for settings.
//
// ── EVERY BOARD READS A REAL BACKEND ──────────────────────────────────────
// Nothing here is a placeholder, and nothing displays a number it invented:
//   updates    `nyxus-update --check`        (same source as SetPageUpdates)
//   health     `nyxus-doctor --json --fast`  (same source as SetPageHealth)
//   snapshots  `snapper list`                (same source as SetPageBackup)
//   protection `nyxus-hemera status --json`  (same source as SetPageSecurity)
// If a backend is absent the board says so in words rather than showing a
// hopeful zero — an installed-but-never-run check reported as "0 problems" is
// the dishonesty GHOST was built to avoid.
//
// ── IT IS A WINDOW, NOT A FLYOUT ──────────────────────────────────────────
// Same `FloatingWindow` as Settings, and the same 960×640, because it is
// Settings' sibling rather than a different design. HORIZON's "transient
// surfaces rise out of the Line" is about transient surfaces; this is
// something you leave open on one monitor while a scan finishes.
//
// ── REFRESH IS EVENT-DRIVEN ───────────────────────────────────────────────
// Every probe runs on OPEN and on an explicit Refresh, never on a timer. The
// repo's rule, learned the hard way: two labels spawning subprocesses every
// 50 ms once starved the event loop badly enough that the lock screen could
// not be unlocked.
//
// ── DEEP (2026-12-01) ─────────────────────────────────────────────────────
// Seven pages on one rail, all fed by condition-io.py (read-only): Overview
// (the ring, the NEEDS YOU queue, six boards), Updates (what is waiting, with
// restart flags, and the history of what changed), Health (every nyxus-doctor
// check with its fix and what happens if you wait), Backup (runs, snapshots,
// the log), Protection (definitions, last scan, the vault queue — the one place
// a person decides Keep / Restore / Delete — and the protection history),
// Reliability (a Reliability-Monitor timeline: crashes, kernel criticals,
// errors per day, updates, failed units) and Security (posture, open ports).
// The rule stays: Condition WATCHES and links; Settings CONFIGURES.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import "./appkit"

AppWindow {
    id: win

    titleText: qsTr("Condition")
    subtitleText: win.subLine
    iconName: "nyxus-condition"
    open: Bus.conditionOpen
    onDismissed: Bus.conditionOpen = false

    implicitWidth: 960
    implicitHeight: 720
    minimumSize: Qt.size(720, 560)

    readonly property color iceInteractive: Theme.rose ? Theme.swaLitState[0] : Theme.swaLookHot
    readonly property color icePrimary: Theme.swaPaleInk
    readonly property color iceHairline: Theme.swaSeamInk
    readonly property color iceFocus: Theme.swaRingInk
    readonly property color heat: Theme.swaWeave
    readonly property color heatGlow: Theme.swaWeaveGlow

    property string tab: "Overview"
    property string note: ""
    function io() { return Quickshell.shellPath("condition-io.py"); }   // the running tree, wherever it is installed
    function kick(p) { p.running = false; p.running = true; }
    function copyText(t) { Quickshell.execDetached(["wl-copy", "-n", "--", String(t)]); }
    function pl(n, one, many) { return String(n) + " " + (Number(n) === 1 ? one : many); }
    function when(t) {
        if (!t)
            return "—";
        var d = (typeof t === "number") ? new Date(t > 1e12 ? t : t * 1000) : new Date(String(t));
        if (isNaN(d.getTime()))
            return String(t);
        var now = new Date(), diff = (now - d) / 1000;
        var hm = Qt.formatTime(d, Prefs.timeFmt);
        if (diff < 60) return qsTr("just now");
        if (diff < 3600) return qsTr("%1 min ago").arg(Math.round(diff / 60));
        if (d.toDateString() === now.toDateString()) return qsTr("today %1").arg(hm);
        var y = new Date(now.getTime() - 86400000);
        if (d.toDateString() === y.toDateString()) return qsTr("yesterday %1").arg(hm);
        return Qt.formatDate(d, "ddd d MMM") + " " + hm;
    }
    function bytes(b) {
        b = Number(b);
        if (isNaN(b)) return "—";
        if (b >= 1e12) return (b / 1e12).toFixed(2) + " TB";
        if (b >= 1e9) return (b / 1e9).toFixed(1) + " GB";
        if (b >= 1e6) return (b / 1e6).toFixed(0) + " MB";
        return Math.round(b / 1e3) + " KB";
    }

    // ── data, each page from one backend call ─────────────────────────────
    property var upd: ({})
    property bool updLoaded: false
    property var hist: ({ transactions: [] })
    property bool histLoaded: false
    property var health: ({ checks: [] })
    property bool healthLoaded: false
    property bool healthFullRun: false
    property var bk: ({})
    property bool bkLoaded: false
    property var prot: ({})
    property bool protLoaded: false
    property var rel: ({ days: [], events: [], failed_units: [] })
    property bool relLoaded: false
    property var sec: ({ items: [], ports: [] })
    property bool secLoaded: false
    readonly property bool probing: updProc.running || healthProc.running || bkProc.running || protProc.running || relProc.running || secProc.running

    // derived — the same honest rules the v2 board had: never a hopeful zero
    readonly property bool updatesUnavailable: win.updLoaded && win.upd.ok === false
    readonly property int updateCount: win.updLoaded && win.upd.ok !== false ? (win.upd.count || 0) : -1
    readonly property var checks: win.health.checks || []
    readonly property int healthOk: win.checks.filter(function (c) { var l = String(c.level || c.status).toLowerCase(); return l === "ok" || l === "pass"; }).length
    readonly property int healthWarn: win.checks.filter(function (c) { return String(c.level || c.status).toLowerCase() === "warn"; }).length
    readonly property int healthFail: win.checks.filter(function (c) { return String(c.level || c.status).toLowerCase() === "fail"; }).length
    readonly property bool healthUnavailable: win.healthLoaded && win.health.ok === false
    readonly property var bkStatus: win.bk.status || null
    readonly property var lastRun: win.bkStatus ? (win.bkStatus.last_run || null) : null
    readonly property bool backupUnavailable: win.bkLoaded && !win.bkStatus
    readonly property bool backupHadRun: !!(win.lastRun && win.lastRun.when)
    readonly property bool backupLastOk: !!(win.lastRun && win.lastRun.ok)
    readonly property var snaps: win.bk.snapshots || []
    readonly property bool snapshotsUnavailable: win.bkLoaded && win.snaps.length === 0 && !!win.bk.snapshots_error
    readonly property var protStatus: win.prot.status || ({})
    readonly property bool hemeraUnavailable: win.protLoaded && win.prot.ok === false
    readonly property var vault: (win.prot.vault || []).filter(function (v) { return v.state === "quarantined" || v.state === "kept" || !v.state; })
    readonly property int quarantineCount: {
        var v = win.protStatus.vault || {};
        return typeof v.awaiting_decision === "number" ? v.awaiting_decision : win.vault.filter(function (x) { return x.state !== "kept"; }).length;
    }
    readonly property var defs: win.prot.defs || win.protStatus.definitions || ({})
    readonly property var lastScan: win.protStatus.last_scan || null
    readonly property string firewall: {
        var it = win.secItem("firewall");
        return it ? String(it.state) : "";
    }
    readonly property var today: (win.rel.days || []).length ? win.rel.days[win.rel.days.length - 1] : null
    readonly property int secOpen: (win.sec.items || []).filter(function (i) { return i.level >= 1; }).length
    function secItem(k) {
        var a = win.sec.items || [];
        for (var i = 0; i < a.length; i++)
            if (a[i].key === k)
                return a[i];
        return null;
    }
    readonly property string subLine: win.probing ? qsTr("Checking…") : (win.needs.length ? win.pl(win.needs.length, qsTr("thing needs you"), qsTr("things need you")) : qsTr("All quiet"))

    // ── the queue. This is why the surface exists. ─────────────────────────
    readonly property var needs: {
        var out = [];
        if (win.quarantineCount > 0)
            out.push({ tag: qsTr("Quarantine"), icon: "shield", go: "Protection", settings: "security",
                       title: win.quarantineCount === 1 ? qsTr("1 file held") : qsTr("%1 files held").arg(win.quarantineCount),
                       sub: qsTr("Held, not deleted — they wait for your decision") });
        if (win.updateCount > 0)
            out.push({ tag: qsTr("Updates"), icon: "dl", go: "Updates", settings: "updates",
                       title: win.updateCount === 1 ? qsTr("1 update ready") : qsTr("%1 updates ready").arg(win.updateCount),
                       sub: (win.upd.restart_needed ? qsTr("Includes system parts that need a restart · ") : "") + qsTr("A snapshot is taken before anything is applied") });
        if (win.upd.kernel_restart_pending)
            out.push({ tag: qsTr("Restart"), icon: "refresh", go: "Updates", settings: "",
                       title: qsTr("Restart to finish the last update"),
                       sub: qsTr("The kernel %1 is still running; the installed one replaces it at the next start").arg(win.upd.running_kernel || "") });
        if (Sys.diskPercent >= 75)
            out.push({ tag: qsTr("Disk"), icon: "disk", go: "Health", settings: "storage",
                       title: qsTr("Root disk at %1%").arg(Sys.diskPercent), sub: Sys.diskText });
        for (var hi = 0; hi < win.checks.length; hi++) {
            var hc = win.checks[hi], lv = String(hc.level || hc.status).toLowerCase();
            if (lv === "fail" || (lv === "warn" && String(hc.service) === "True"))
                out.push({ tag: lv === "fail" ? qsTr("Failing") : qsTr("Service"), icon: "warn", go: "Health", settings: "health", key: hc.name,
                           title: String(hc.name || ""), sub: (hc.if_ignored ? qsTr("If you wait: ") + hc.if_ignored : (hc.fix || hc.detail || "")) });
        }
        if (win.backupLoaded2 && win.backupHadRun && !win.backupLastOk)
            out.push({ tag: qsTr("Backup"), icon: "dl", go: "Backup", settings: "backup", title: qsTr("The last backup failed"), sub: win.when(win.lastRun.when) });
        if (win.today && win.today.crashes > 0)
            out.push({ tag: qsTr("Stability"), icon: "warn", go: "Reliability", settings: "",
                       title: win.today.crashes === 1 ? qsTr("1 program crashed today") : qsTr("%1 programs crashed today").arg(win.today.crashes),
                       sub: qsTr("Reliability shows which, and the details") });
        if (win.firewall === "off")
            out.push({ tag: qsTr("Firewall"), icon: "shield", go: "Security", settings: "firewall",
                       title: qsTr("Firewall is off"), sub: qsTr("Inbound is open. Security still has the switch.") });
        return out;
    }
    readonly property bool backupLoaded2: win.bkLoaded

    // ── the ring: how many of the six boards are green — a real count, never a score ──
    readonly property var boards: [
        { key: "prot", head: qsTr("PROTECTION"), go: "Protection", settings: "security",
          ok: win.protLoaded && !win.hemeraUnavailable && win.quarantineCount === 0,
          reading: !win.protLoaded ? "…" : (win.hemeraUnavailable ? qsTr("unavailable") : (win.quarantineCount > 0 ? qsTr("%1 held").arg(win.quarantineCount) : (win.defs.present ? qsTr("Active") : qsTr("No definitions")))),
          detail: !win.protLoaded ? "" : (win.hemeraUnavailable ? qsTr("nyxus-hemera is not installed") : (win.lastScan ? qsTr("Last scan %1 · %2").arg(win.when(win.lastScan.finished)).arg(String(win.lastScan.result || "").replace(/-/g, " ")) : qsTr("Never scanned"))) },
        { key: "upd", head: qsTr("UPDATES"), go: "Updates", settings: "updates",
          ok: win.updLoaded && !win.updatesUnavailable && win.updateCount === 0 && !win.upd.kernel_restart_pending,
          reading: !win.updLoaded ? "…" : (win.updatesUnavailable ? qsTr("unavailable") : (win.updateCount === 0 ? qsTr("Up to date") : qsTr("%1 waiting").arg(win.updateCount))),
          detail: !win.updLoaded ? qsTr("Checking the mirrors…") : (win.upd.kernel_restart_pending ? qsTr("Restart to finish the last update") : qsTr("Last upgrade %1").arg(win.when(win.upd.last_upgrade))) },
        { key: "bk", head: qsTr("BACKUP"), go: "Backup", settings: "backup",
          ok: win.bkLoaded && (win.backupHadRun ? win.backupLastOk : win.snaps.length > 0),
          reading: !win.bkLoaded ? "…" : (win.backupHadRun ? (win.backupLastOk ? qsTr("Backed up") : qsTr("Last run failed")) : (win.backupUnavailable ? qsTr("unavailable") : qsTr("Never run"))),
          detail: win.backupHadRun ? qsTr("%1 · %2").arg(win.when(win.lastRun.when)).arg(win.bytes(win.lastRun.bytes)) : qsTr("No off-disk backup yet") },
        { key: "heal", head: qsTr("HEALTH"), go: "Health", settings: "health",
          ok: win.healthLoaded && !win.healthUnavailable && win.healthFail === 0 && win.healthWarn === 0,
          reading: !win.healthLoaded ? "…" : (win.healthUnavailable ? qsTr("unavailable") : (win.healthFail ? qsTr("%1 failing").arg(win.healthFail) : (win.healthWarn ? qsTr("%1 to look at").arg(win.healthWarn) : qsTr("All good")))),
          detail: win.healthLoaded && !win.healthUnavailable ? qsTr("%1 of %2 checks fine").arg(win.healthOk).arg(win.checks.length) : "" },
        { key: "rel", head: qsTr("STABILITY"), go: "Reliability", settings: "",
          ok: win.relLoaded && !!win.today && win.today.crashes === 0 && win.today.kernel === 0,
          reading: !win.relLoaded ? "…" : (win.today ? qsTr("%1 / 10").arg(win.today.score) : "—"),
          detail: win.today ? qsTr("Today: %1 · %2").arg(win.pl(win.today.crashes, qsTr("crash"), qsTr("crashes"))).arg(win.pl(win.today.errors, qsTr("error"), qsTr("errors"))) : "" },
        { key: "sec", head: qsTr("SECURITY"), go: "Security", settings: "security",
          ok: win.secLoaded && win.secOpen === 0,
          reading: !win.secLoaded ? "…" : (win.secOpen === 0 ? qsTr("All on") : qsTr("%1 off").arg(win.secOpen)),
          detail: win.secLoaded ? qsTr("Firewall %1 · Secure Boot %2").arg(win.firewall || "—").arg(win.secItem("secureboot") ? win.secItem("secureboot").state : "—") : "" }
    ]
    readonly property int okBoards: win.boards.filter(function (b) { return b.ok; }).length
    readonly property bool checked: win.updLoaded || win.healthLoaded || win.protLoaded || win.relLoaded

    // ── loading ───────────────────────────────────────────────────────────
    function refresh() {
        win.kick(updProc);
        win.kick(healthProc);
        win.kick(bkProc);
        win.kick(protProc);
        win.kick(relProc);
        win.kick(secProc);
        if (win.tab === "Updates" || win.histLoaded)
            win.kick(histProc);
    }
    function refreshPage() {
        if (win.tab === "Updates") { win.kick(updProc); win.kick(histProc); }
        else if (win.tab === "Health") win.kick(healthProc);
        else if (win.tab === "Backup") win.kick(bkProc);
        else if (win.tab === "Protection") win.kick(protProc);
        else if (win.tab === "Reliability") win.kick(relProc);
        else if (win.tab === "Security") win.kick(secProc);
        else win.refresh();
    }
    function runHealth(full) {
        win.healthFullRun = full;
        healthProc.command = ["python3", win.io(), "health"].concat(full ? ["full"] : []);
        win.kick(healthProc);
        win.note = full ? qsTr("Running the full health check (slower, includes the update check)…") : qsTr("Re-running the health checks…");
    }
    onVisibleChanged: if (visible) win.refresh()
    onTabChanged: {
        if (win.tab === "Updates" && !win.histLoaded)
            win.kick(histProc);
        Qt.callLater(win.focusPage);
    }
    Connections {
        target: Bus
        function onConditionGoChanged() { win.takeGo(); }
    }
    function takeGo() {
        if (Bus.conditionGo === "") return;
        for (var i = 0; i < win.tabs.length; i++)
            if (win.tabs[i].id === Bus.conditionGo) { win.tab = win.tabs[i].id; break; }
        Bus.conditionGo = "";
    }
    // built on demand (AppSlot): Bus.openCondition(page) named the page before this window existed
    Component.onCompleted: win.takeGo()
    function settings(key) {
        if (!key)
            return;
        Bus.conditionOpen = false;
        Bus.openSettings(key);
    }
    component Probe: Process {
        id: pr
        property var sink: null
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                var j = null;
                try { j = JSON.parse(String(this.text)); } catch (e) { j = { ok: false, error: qsTr("The check gave no answer.") }; }
                if (pr.sink) pr.sink(j);
            }
        }
    }
    Probe { id: updProc; command: ["python3", win.io(), "updates"]; sink: function (j) { win.upd = j; win.updLoaded = true; if (j.ok !== false) UpdateWatch.publish(j.count || 0); } }
    Probe { id: histProc; command: ["python3", win.io(), "history", "90"]; sink: function (j) { win.hist = j; win.histLoaded = true; } }
    Probe { id: healthProc; command: ["python3", win.io(), "health"]; sink: function (j) { win.health = j; win.healthLoaded = true; if (win.note.indexOf(qsTr("health")) >= 0) win.note = qsTr("Health checked %1").arg(win.when(Date.now())); } }
    Probe { id: bkProc; command: ["python3", win.io(), "backup"]; sink: function (j) { win.bk = j; win.bkLoaded = true; } }
    Probe { id: protProc; command: ["python3", win.io(), "protection"]; sink: function (j) { win.prot = j; win.protLoaded = true; } }
    Probe { id: relProc; command: ["python3", win.io(), "reliability", "14"]; sink: function (j) { win.rel = j; win.relLoaded = true; } }
    Probe { id: secProc; command: ["python3", win.io(), "security"]; sink: function (j) { win.sec = j; win.secLoaded = true; } }
    Probe { id: crashProc; command: ["true"]; sink: function (j) { win.sheetLines = j.ok ? j.lines : [j.error || qsTr("No record of that crash.")]; } }
    Probe { id: journalProc; command: ["true"]; sink: function (j) { win.sheetLines = j.ok ? (j.lines.length ? j.lines : [qsTr("No error-level messages that day.")]) : [j.error || ""]; } }
    Process {
        id: vaultAct
        running: false
        command: ["true"]
        property string what: ""
        onExited: function (code) {
            win.note = code === 0 ? vaultAct.what : qsTr("Hemera refused that (exit %1).").arg(code);
            win.kick(protProc);
        }
    }
    function vaultDo(item, verb) {
        var id = String(item.id || "");
        if (!id.length)
            return;
        var name = String(item.origin || item.original || item.path || item.name || id).replace(/^.*\//, "");
        var run = function () {
            vaultAct.what = verb === "keep" ? qsTr("Kept %1 isolated").arg(name) : (verb === "restore" ? qsTr("Restored %1").arg(name) : qsTr("Deleted %1").arg(name));
            vaultAct.command = ["nyxus-hemera", "vault", verb, id];
            win.kick(vaultAct);
        };
        if (verb === "keep")
            return run();
        ask.show(verb === "delete"
                 ? { title: qsTr("Delete “%1” for good?").arg(name), body: qsTr("The isolated copy is removed from the vault."), warn: qsTr("This cannot be undone."),
                     choices: [{ id: "go", label: qsTr("Delete"), danger: true }] }
                 : { title: qsTr("Put “%1” back?").arg(name), body: qsTr("It goes back to %1, exactly as it was found. Only do this if you trust it.").arg(String(item.origin || item.original || item.path || qsTr("where it was"))),
                     choices: [{ id: "go", label: qsTr("Restore") }] },
                 function (c) { if (c === "go") run(); });
    }

    // ── sheets: a crash's details, a day's error log ─────────────────────
    property string sheetTitle: ""
    property var sheetLines: []
    property bool sheetOpen: false
    function showCrash(ev) {
        win.sheetTitle = ev.title + " · " + win.when(ev.t);
        win.sheetLines = [qsTr("Reading the crash record…")];
        win.sheetOpen = true;
        crashProc.command = ["python3", win.io(), "crash", String(ev.pid)];
        win.kick(crashProc);
    }
    function showJournal(day) {
        win.sheetTitle = qsTr("Error-level messages · %1").arg(day);
        win.sheetLines = [qsTr("Reading the journal…")];
        win.sheetOpen = true;
        journalProc.command = ["python3", win.io(), "journal", String(day)];
        win.kick(journalProc);
    }
    component IceBtn: SetButton {
        id: ib
        signal tapped()
        small: true
        ghost: !ib.primary
        onClicked: ib.tapped()
    }


    component Panel: Item {
        id: panel
        property string kicker: ""
        property string trailing: ""
        property string pipKind: ""
        property bool live: false
        property real bodySpacing: Theme.s2
        default property alias content: bodyCol.data
        Layout.fillWidth: true
        implicitHeight: 120
        clip: true
        readonly property bool hot: panelHov.hovered
        HoverHandler { id: panelHov }
        SetEtch { bleed: Theme.mxBleed; mx: Theme.mx
            anchors.fill: parent
            cut: Theme.instChamfer
            edge: panel.hot ? FaceKit.instLine : FaceKit.instLineSoft
            fill: FaceKit.a(Theme.swaVoid, 0.34)
        }
        ColumnLayout {
            anchors.fill: parent
            anchors.margins: Theme.s5
            spacing: Theme.s3
            RowLayout {
                Layout.fillWidth: true
                visible: panel.kicker.length > 0
                spacing: Theme.s3
                StatusPip { mx: Theme.mx
                    tip: true
                    color: Theme.swaPipInk(kind)
                    visible: panel.pipKind.length > 0
                    kind: panel.pipKind
                    pulse: panel.live
                    Layout.alignment: Qt.AlignVCenter
                }
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    text: panel.kicker
                    color: FaceKit.instDim
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tCaption
                    font.weight: Theme.wStrong
                    font.letterSpacing: Theme.trackMicro
                    elide: Text.ElideRight
                    clip: true
                }
                Text {
                    renderType: Theme.textCrisp
                    visible: panel.trailing.length > 0
                    text: panel.trailing
                    color: FaceKit.instMuted
                    font.family: Theme.swaNum
                    font.pixelSize: Theme.tMicro
                    font.features: ({ "tnum": 1 })
                    elide: Text.ElideRight
                    clip: true
                }
            }
            ColumnLayout {
                id: bodyCol
                Layout.fillWidth: true
                Layout.fillHeight: true
                spacing: panel.bodySpacing
            }
        }
    }

    // Label on the left, value on the right — the spec-sheet row. Missing
    // values fall to an em dash rather than an empty gap, so an absent field
    // reads as "unavailable" and never as blank-that-might-be-zero.

    component StatLine: RowLayout {
        id: statLine
        property string label: ""
        property string value: ""
        property color tone: Theme.swaTextValue
        property bool strong: false
        Layout.fillWidth: true
        spacing: Theme.s4
        // Phase 10: every figure can be copied (right-click)
        TapHandler { acceptedButtons: Qt.RightButton; onTapped: win.copyMenu(statLine.label, win.n(statLine.value)) }
        Text {
            renderType: Theme.textCrisp
            textFormat: Text.PlainText
            text: statLine.label
            color: FaceKit.instDim
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption
            elide: Text.ElideRight
            clip: true
        }
        Item { Layout.fillWidth: true; Layout.minimumWidth: Theme.s4 }
        Text {
            renderType: Theme.textCrisp
            text: win.n(statLine.value)
            color: statLine.tone
            font.family: Theme.swaNum
            font.pixelSize: Theme.tCaption
            font.weight: statLine.strong ? Theme.wStrong : Font.Normal
            font.features: ({ "tnum": 1 })
            horizontalAlignment: Text.AlignRight
            elide: Text.ElideRight
            clip: true
            // Keep the value column bounded without binding its maximum back
            // to the RowLayout width; that self-reference causes recursive
            // layout recalculation in Qt Quick Layouts.
            Layout.maximumWidth: 320
        }
    }

    // Label · bar · value. The bar track is the accent at low alpha so an
    // empty run reads as the channel the fill runs in, not a scuff — the same
    // reasoning AppCard's meter carries (TRK-4149).

    component ChipTag: Item {
        property string text: ""
        property bool on: true
        property bool accent: false
        implicitHeight: 20
        implicitWidth: Theme.up4(ctLab.implicitWidth + 2 * Theme.s4)
        SetEtch { bleed: Theme.mxBleed; mx: Theme.mx
            anchors.fill: parent
            cut: 4
            fill: parent.on ? (parent.accent ? FaceKit.instWashHot : FaceKit.instWash) : "transparent"
            edge: parent.on ? FaceKit.instLine : FaceKit.instLineSoft
        }
        Text {
            renderType: Theme.textCrisp
            id: ctLab
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: parent.text
            color: parent.on ? Theme.swaTextValue : FaceKit.instDim
            font.family: Theme.fUi
            font.pixelSize: Theme.tMicro
            font.weight: parent.on ? Theme.wStrong : Font.Normal
        }
    }

    // A tall segmented bar for the memory breakdown — used, cached, free —
    // stacked so the whole of RAM is one honest picture rather than a single
    // "used" number that hides the reclaimable cache.

    component ListLine: Item {
        id: ll
        property string icon: ""
        property string title: ""
        property string sub: ""
        property string value: ""
        property string badge: ""
        property bool head: false
        property bool folded: false
        property bool selected: false
        property bool warn: false
        property int indent: 0
        signal clicked(int mods)
        signal doubleClicked()
        signal menu()
        height: ll.head ? 30 : (ll.sub.length ? 40 : 28)
        HoverHandler { id: llHov }
        TapHandler { id: rfTap1; onTapped: ll.clicked(point.modifiers); onDoubleTapped: ll.doubleClicked() }
        TapHandler { acceptedButtons: Qt.RightButton; onTapped: ll.menu() }
        RoseFace {
            plain: true; asRow: true; on: ll.selected; pressed: rfTap1.pressed; hot: llHov.hovered; rowLit: ll.ListView.view && ll.ListView.view.activeFocus ? 0.5 : 0.28
            anchors.fill: parent
            anchors.topMargin: 1
            anchors.bottomMargin: 1
            radius: 5
            color: ll.selected ? FaceKit.instWashHot : (llHov.hovered ? FaceKit.instWash : "transparent")
            border.width: ll.selected && ll.ListView.view && ll.ListView.view.activeFocus ? 1 : 0
            border.color: win.iceFocus
        }
        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: Theme.s3 + ll.indent
            anchors.rightMargin: Theme.s4
            spacing: Theme.s3
            GlyphIcon {
                visible: ll.head
                size: 10
                name: ll.folded ? "chev" : "chevd"
                color: FaceKit.instDim
            }
            GlyphIcon {
                visible: ll.icon.length > 0
                size: 14
                name: ll.icon.length ? ll.icon : "chip"
                color: ll.warn ? win.heat : (ll.head ? FaceKit.instAcc : FaceKit.instMuted)
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    textFormat: Text.PlainText
                    text: ll.title
                    color: ll.head ? FaceKit.instDim : Theme.swaTextValue
                    font.family: ll.head ? Theme.fUi : Theme.fUi
                    font.pixelSize: ll.head ? Theme.tCaption : Theme.tLabel
                    font.weight: ll.head ? Theme.wStrong : Font.Normal
                    font.letterSpacing: ll.head ? Theme.trackMicro : 0
                    elide: Text.ElideRight
                }
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    visible: ll.sub.length > 0
                    textFormat: Text.PlainText
                    text: ll.sub
                    color: FaceKit.instMuted
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tMicro
                    elide: Text.ElideRight
                }
            }
            Text {
                renderType: Theme.textCrisp
                visible: ll.badge.length > 0
                text: ll.badge
                color: win.heatGlow
                font.family: Theme.fUi
                font.pixelSize: Theme.tMicro
                font.weight: Theme.wStrong
            }
            Text {
                renderType: Theme.textCrisp
                visible: ll.value.length > 0
                text: ll.value
                color: ll.warn ? win.heatGlow : FaceKit.instMuted
                font.family: Theme.swaNum
                font.pixelSize: Theme.tCaption
                font.features: ({ "tnum": 1 })
            }
        }
    }

    // A property row in a detail pane: label column, value that wraps, right-click copies.

    component PropLine: Item {
        id: pl
        property string label: ""
        property string value: ""
        property bool warn: false
        Layout.fillWidth: true
        implicitHeight: Math.max(20, plVal.implicitHeight + 4)
        HoverHandler { id: plHov }
        TapHandler { acceptedButtons: Qt.RightButton; onTapped: win.copyMenu(pl.label, pl.value) }
        TapHandler { onDoubleTapped: win.copyText(pl.value) }
        RoseFace {
            plain: true; asRow: true; hot: plHov.hovered
            anchors.fill: parent
            anchors.leftMargin: -Theme.s2
            anchors.rightMargin: -Theme.s2
            radius: 3
            color: plHov.hovered ? FaceKit.instWash : "transparent"
        }
        Text {
            renderType: Theme.textCrisp
            id: plLab
            anchors.left: parent.left
            anchors.top: parent.top
            anchors.topMargin: 2
            width: Math.min(150, parent.width * 0.36)
            textFormat: Text.PlainText
            text: pl.label
            color: FaceKit.instDim
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption
            elide: Text.ElideRight
        }
        Text {
            renderType: Theme.textCrisp
            id: plVal
            anchors.left: plLab.right
            anchors.leftMargin: Theme.s3
            anchors.right: parent.right
            anchors.top: parent.top
            anchors.topMargin: 2
            text: win.n(pl.value)
            color: pl.warn ? win.heatGlow : Theme.swaTextValue
            font.family: Theme.swaNum; font.features: Theme.swaTnum
            font.pixelSize: Theme.tCaption
            wrapMode: Text.WrapAnywhere
        }
    }

    // Page header used by the deep pages: title, a live line, trailing controls.

    component PageHead: RowLayout {
        id: ph
        property string title: ""
        property string line: ""
        default property alias trailing: phTail.data
        Layout.fillWidth: true
        spacing: Theme.s4
        ColumnLayout {
            spacing: 0
            Layout.fillWidth: true
            Text {
                renderType: Theme.textCrisp
                textFormat: Text.PlainText
                text: ph.title
                color: Theme.swaTextValue
                font.family: Theme.fUiTitle
                font.pixelSize: Theme.tDisplay
                font.weight: Font.DemiBold
            }
            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                visible: ph.line.length > 0
                textFormat: Text.PlainText
                text: ph.line
                color: FaceKit.instMuted
                font.family: Theme.fUi
                font.pixelSize: Theme.tCaption
                elide: Text.ElideRight
            }
        }
        RowLayout {
            id: phTail
            spacing: Theme.s3
        }
    }



    function n(v) { return (v === null || v === undefined || v === "") ? "—" : v; }
    function copyMenu(label, value) {
        var v = String(value || "").trim(), l = String(label || "").trim();
        if (!v.length || v === "—")
            return;
        var rows = [{ label: qsTr("Copy value"), icon: "clip", action: function () { win.copyText(v); } }];
        if (l.length)
            rows.push({ label: qsTr("Copy “%1: %2”").arg(l).arg(v.length > 24 ? v.slice(0, 24) + "…" : v), icon: "clip", action: function () { win.copyText(l + ": " + v); } });
        Menu.openAtPointer(rows, null, l || qsTr("Condition"), 0, 0);
    }
    readonly property var tabs: [
        { id: "Overview", label: qsTr("Overview"), icon: "apps" },
        { id: "Updates", label: qsTr("Updates"), icon: "dl" },
        { id: "Health", label: qsTr("Health"), icon: "heart" },
        { id: "Backup", label: qsTr("Backup"), icon: "disk" },
        { id: "Protection", label: qsTr("Protection"), icon: "shield" },
        { id: "Reliability", label: qsTr("Reliability"), icon: "log" },
        { id: "Security", label: qsTr("Security"), icon: "lock" }
    ]
    function tabCount(id) {
        if (id === "Updates") return win.updateCount > 0 ? String(win.updateCount) : (win.upd.kernel_restart_pending ? "!" : "");
        if (id === "Health") return win.healthFail + win.healthWarn > 0 ? String(win.healthFail + win.healthWarn) : "";
        if (id === "Protection") return win.quarantineCount > 0 ? String(win.quarantineCount) : "";
        if (id === "Reliability") return win.today && win.today.crashes > 0 ? String(win.today.crashes) : "";
        if (id === "Security") return win.secOpen > 0 ? String(win.secOpen) : "";
        if (id === "Backup") return win.bkLoaded && win.backupHadRun && !win.backupLastOk ? "!" : "";
        return "";
    }
    function stepTab(d) {
        var i = 0;
        for (var k = 0; k < win.tabs.length; k++)
            if (win.tabs[k].id === win.tab)
                i = k;
        win.tab = win.tabs[(i + d + win.tabs.length) % win.tabs.length].id;
    }
    function focusPage() {
        if (win.tab === "Updates") updList.forceActiveFocus();
        else if (win.tab === "Health") healthList.forceActiveFocus();
        else if (win.tab === "Reliability") evList.forceActiveFocus();
        else if (win.tab === "Protection") vaultList.forceActiveFocus();
        else if (win.tab === "Security") secList.forceActiveFocus();
        else if (win.tab === "Overview") needList.forceActiveFocus();
    }
    // Esc peels one layer at a time: a sheet, then a filter, then the window.
    Shortcut {
        sequences: ["Escape"]
        enabled: win.visible && !ask.shown
        onActivated: {
            if (win.sheetOpen) { win.sheetOpen = false; return; }
            if (win.updQuery.length || win.healthOnlyProblems || win.relDay.length) { win.updQuery = ""; updField.text = ""; win.healthOnlyProblems = false; win.relDay = ""; return; }
            Bus.conditionOpen = false;
        }
    }
    Shortcut { sequences: ["F5", "Ctrl+R"]; enabled: win.visible; onActivated: win.refreshPage() }
    Shortcut { sequences: ["Ctrl+Shift+R"]; enabled: win.visible; onActivated: win.refresh() }
    Shortcut { sequences: ["Ctrl+Tab", "Ctrl+PgDown"]; enabled: win.visible && !win.sheetOpen; onActivated: win.stepTab(1) }
    Shortcut { sequences: ["Ctrl+Shift+Tab", "Ctrl+PgUp"]; enabled: win.visible && !win.sheetOpen; onActivated: win.stepTab(-1) }
    Shortcut { sequence: "Ctrl+1"; enabled: win.visible; onActivated: win.tab = win.tabs[0].id }
    Shortcut { sequence: "Ctrl+2"; enabled: win.visible; onActivated: win.tab = win.tabs[1].id }
    Shortcut { sequence: "Ctrl+3"; enabled: win.visible; onActivated: win.tab = win.tabs[2].id }
    Shortcut { sequence: "Ctrl+4"; enabled: win.visible; onActivated: win.tab = win.tabs[3].id }
    Shortcut { sequence: "Ctrl+5"; enabled: win.visible; onActivated: win.tab = win.tabs[4].id }
    Shortcut { sequence: "Ctrl+6"; enabled: win.visible; onActivated: win.tab = win.tabs[5].id }
    Shortcut { sequence: "Ctrl+7"; enabled: win.visible; onActivated: win.tab = win.tabs[6].id }
    Shortcut { sequences: ["Ctrl+F"]; enabled: win.visible && win.tab === "Updates"; onActivated: updField.focusField() }
    Shortcut { sequences: ["Ctrl+Shift+C"]; enabled: win.visible; onActivated: win.copySummary() }
    function copySummary() {
        var t = [qsTr("Condition — %1").arg(Qt.formatDateTime(new Date(), ("yyyy-MM-dd " + Prefs.timeFmt)))];
        for (var i = 0; i < win.boards.length; i++)
            t.push(win.boards[i].head + ": " + win.boards[i].reading + (win.boards[i].detail ? " — " + win.boards[i].detail : ""));
        if (win.needs.length) {
            t.push("", qsTr("Needs you:"));
            for (var k = 0; k < win.needs.length; k++)
                t.push("  " + win.needs[k].tag + ": " + win.needs[k].title + " — " + win.needs[k].sub);
        }
        win.copyText(t.join("\n"));
        win.note = qsTr("Summary copied");
    }

    component TabChip: AppNav {
        id: chip
        property string tid: ""
        label: ""
        current: win.tab === chip.tid
        onTapped: win.tab = chip.tid
    }

    RowLayout {
        anchors.fill: parent
        spacing: 0
        // ── rail ──
        Item {
            Layout.preferredWidth: 184
            Layout.maximumWidth: 184
            Layout.fillHeight: true
            ColumnLayout {
                anchors.fill: parent
                anchors.rightMargin: Theme.s5
                spacing: Theme.s2
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s3
                    Text {
                        renderType: Theme.textCrisp
                        text: qsTr("CONDITION")
                        color: FaceKit.instDim
                        font.family: Theme.swaNum; font.features: Theme.swaTnum
                        font.pixelSize: Theme.instTLabel
                        font.weight: Font.DemiBold
                        font.letterSpacing: 0.16 * Theme.instTLabel
                    }
                    Item { Layout.fillWidth: true }
                    SetPill {
                        text: win.probing ? qsTr("checking") : (win.needs.length ? qsTr("needs you") : qsTr("quiet"))
                        level: win.probing ? 1 : (win.needs.length ? 1 : 0)
                    }
                }
                Item { Layout.preferredHeight: Theme.s2 }
                Repeater {
                    model: win.tabs
                    TabChip {
                        required property var modelData
                        Layout.fillWidth: true
                        tid: modelData.id
                        label: modelData.label
                        icon: modelData.icon
                        count: win.tabCount(modelData.id)
                    }
                }
                Item { Layout.fillHeight: true }
                IceBtn {
                    Layout.fillWidth: true
                    primary: true
                    icon: "refresh"
                    text: win.probing ? qsTr("Checking…") : qsTr("Check everything")
                    busy: win.probing
                    onTapped: win.refresh()
                }
                IceBtn {
                    Layout.fillWidth: true
                    text: qsTr("Copy summary")
                    onTapped: win.copySummary()
                }
                Text {
                    renderType: Theme.textCrisp
                    Layout.fillWidth: true
                    visible: win.note.length > 0
                    textFormat: Text.PlainText
                    text: win.note
                    color: FaceKit.instMuted
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tMicro
                    wrapMode: Text.WordWrap
                    maximumLineCount: 3
                    elide: Text.ElideRight
                }
            }
        }
        Item {
            Layout.fillWidth: true
            Layout.fillHeight: true

            // ── OVERVIEW: the ring, NEEDS YOU, six boards ────────────
            ColumnLayout {
                anchors.fill: parent
                visible: win.tab === "Overview"
                spacing: Theme.s4
                // cond-ring-1212: the centre-piece: the six boards as one ring, beside the summary
                RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s6
                ConditionRing {
                    id: condRing
                    Layout.preferredWidth: 176; Layout.preferredHeight: 176
                    Layout.alignment: Qt.AlignVCenter
                    Layout.leftMargin: Theme.s4
                    boards: win.boards
                    checked: win.checked && !win.probing
                    onOpened: function (i) { win.tab = win.boards[i].go; }
                }
                AppInst {
                    Layout.fillWidth: true
                    label: qsTr("Overall")
                    status: win.probing ? qsTr("Checking") : (!win.checked ? qsTr("Not checked") : (win.okBoards === win.boards.length ? qsTr("Healthy") : qsTr("Needs you")))
                    level: win.probing ? 1 : (!win.checked ? -1 : (win.okBoards === win.boards.length ? 0 : 1))
                    // (the count of boards is the ring beside this now: no second "3 / 6" here)
                    readouts: [
                        { label: qsTr("Updates"), value: win.updatesUnavailable ? "n/a" : (win.updateCount < 0 ? "—" : String(win.updateCount)), level: win.updateCount > 0 ? 1 : 0 },
                        { label: qsTr("Checks"), value: String(win.healthFail + win.healthWarn), unit: qsTr("to look at"), level: win.healthFail > 0 ? 2 : (win.healthWarn > 0 ? 1 : 0) },
                        { label: qsTr("Storage"), value: String(Sys.diskPercent), unit: "%", level: Sys.diskPercent >= 90 ? 2 : (Sys.diskPercent >= 75 ? 1 : 0) },
                        { label: qsTr("Stability"), value: win.today ? String(win.today.score) : "—", unit: "/10", level: win.today && win.today.score < 5 ? 2 : (win.today && win.today.score < 8 ? 1 : 0) }
                    ]
                }
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s3
                    Text {
                        renderType: Theme.textCrisp
                        text: qsTr("NEEDS YOU")
                        color: FaceKit.instDim
                        font.family: Theme.swaNum; font.features: Theme.swaTnum
                        font.pixelSize: Theme.instTLabel
                        font.weight: Font.DemiBold
                        font.letterSpacing: 0.16 * Theme.instTLabel
                    }
                    Text {
                        renderType: Theme.textCrisp
                        text: String(win.needs.length)
                        color: FaceKit.instDim
                        font.family: Theme.swaNum; font.features: Theme.swaTnum
                        font.pixelSize: Theme.instTLabel
                    }
                    Item { Layout.fillWidth: true }
                    Text {
                        renderType: Theme.textCrisp
                        text: qsTr("Enter opens · right-click for more")
                        color: FaceKit.instDim
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tMicro
                        visible: win.needs.length > 0
                    }
                }
                Item {
                    Layout.fillWidth: true
                    Layout.preferredHeight: win.needs.length === 0 ? 44 : Math.min(needList.contentHeight + Theme.s3 * 2, 184)
                    SetEtch { bleed: Theme.mxBleed; mx: Theme.mx; anchors.fill: parent; cut: Theme.instChamfer; edge: FaceKit.instLineSoft; fill: FaceKit.a(Theme.swaVoid, 0.34) }
                    Text {
                        renderType: Theme.textCrisp
                        anchors.fill: parent
                        anchors.leftMargin: Theme.s5
                        visible: win.needs.length === 0
                        verticalAlignment: Text.AlignVCenter
                        text: win.checked ? qsTr("Nothing needs you. Every board below is quiet.") : qsTr("Checking every board…")
                        color: FaceKit.instMuted
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                    }
                    ListView {
                        id: needList
                        anchors.fill: parent
                        anchors.margins: Theme.s3
                        clip: true
                        activeFocusOnTab: true
                        boundsBehavior: Flickable.StopAtBounds
                        model: win.needs
                        property int sel: 0
                        Keys.onPressed: function (ev) {
                            if (ev.key === Qt.Key_Down) needList.sel = Math.min(win.needs.length - 1, needList.sel + 1);
                            else if (ev.key === Qt.Key_Up) needList.sel = Math.max(0, needList.sel - 1);
                            else if ((ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) && win.needs[needList.sel]) win.tab = win.needs[needList.sel].go;
                            else if ((ev.key === Qt.Key_Menu || (ev.key === Qt.Key_F10 && (ev.modifiers & Qt.ShiftModifier))) && win.needs[needList.sel]) win.needMenu(win.needs[needList.sel]);
                            else if ((ev.modifiers & Qt.ControlModifier) && ev.key === Qt.Key_C && win.needs[needList.sel]) win.copyText(win.needs[needList.sel].title + " — " + win.needs[needList.sel].sub);
                            else return;
                            ev.accepted = true;
                        }
                        delegate: ListLine {
                            required property var modelData
                            required property int index
                            width: needList.width - Theme.s2
                            icon: modelData.icon
                            title: modelData.title
                            sub: modelData.sub
                            value: modelData.tag
                            warn: true
                            selected: needList.activeFocus && needList.sel === index
                            onClicked: function (m) { needList.sel = index; win.tab = modelData.go; }
                            onMenu: { needList.sel = index; win.needMenu(modelData); }
                        }
                    }
                }
                GridLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    columns: 3
                    columnSpacing: Theme.s4
                    rowSpacing: Theme.s4
                    Repeater {
                        model: win.boards
                        Item {
                            id: board
                            required property var modelData
                            required property int index
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            Layout.minimumHeight: 104
                            HoverHandler { id: bHov; cursorShape: Qt.PointingHandCursor
                                           onHoveredChanged: { if (hovered) condRing.point = board.index; else if (condRing.point === board.index) condRing.point = -1; } }
                            TapHandler { onTapped: win.tab = board.modelData.go }
                            TapHandler {
                                acceptedButtons: Qt.RightButton
                                onTapped: {
                                    var rows = [{ label: qsTr("Open %1").arg(board.modelData.go), icon: "chev", action: function () { win.tab = board.modelData.go; } }];
                                    if (board.modelData.settings)
                                        rows.push({ label: qsTr("Open in Settings"), icon: "gear", action: function () { win.settings(board.modelData.settings); } });
                                    rows.push({ label: qsTr("Copy"), icon: "clip", action: function () { win.copyText(board.modelData.head + ": " + board.modelData.reading + " — " + board.modelData.detail); } });
                                    Menu.openAtPointer(rows, null, board.modelData.head, 0, 0);
                                }
                            }
                            SetEtch { bleed: Theme.mxBleed; mx: Theme.mx
                                anchors.fill: parent
                                cut: Theme.instChamferTile
                                edge: bHov.hovered ? FaceKit.instLine : FaceKit.instLineSoft
                                fill: bHov.hovered ? FaceKit.instWashHot : FaceKit.instWash
                            }
                            ColumnLayout {
                                anchors.fill: parent
                                anchors.margins: Theme.s4
                                spacing: Theme.s2
                                RowLayout {
                                    Layout.fillWidth: true
                                    Text {
                                        renderType: Theme.textCrisp
                                        text: board.modelData.head
                                        color: FaceKit.instDim
                                        font.family: Theme.swaNum; font.features: Theme.swaTnum
                                        font.pixelSize: Theme.instTLabel
                                        font.weight: Font.DemiBold
                                        font.letterSpacing: 0.16 * Theme.instTLabel
                                    }
                                    Item { Layout.fillWidth: true }
                                    SetPill { visible: win.checked && board.modelData.reading !== "…"; text: board.modelData.ok ? qsTr("OK") : qsTr("Look"); level: board.modelData.ok ? 0 : 1 }
                                }
                                Text {
                                    renderType: Theme.textCrisp
                                    Layout.fillWidth: true
                                    text: board.modelData.reading
                                    color: FaceKit.text
                                    font.family: Theme.swaTech; font.features: Theme.swaTnum
                                    font.pixelSize: Theme.instTRead
                                    font.weight: Theme.swaHeroW(Font.Bold)
                                    fontSizeMode: Text.HorizontalFit
                                    minimumPixelSize: Theme.instTTitle
                                }
                                Text {
                                    renderType: Theme.textCrisp
                                    Layout.fillWidth: true
                                    text: board.modelData.detail
                                    color: FaceKit.instDim
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.instTCap
                                    wrapMode: Text.WordWrap
                                    maximumLineCount: 2
                                    elide: Text.ElideRight
                                }
                                Item { Layout.fillHeight: true }
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: Theme.s2
                                    Text {
                                        renderType: Theme.textCrisp
                                        text: qsTr("Open ›")
                                        color: bHov.hovered ? win.iceInteractive : FaceKit.instMuted
                                        font.family: Theme.fUi
                                        font.pixelSize: Theme.tCaption
                                    }
                                    Item { Layout.fillWidth: true }
                                    SetButton {
                                        small: true; ghost: true
                                        visible: board.modelData.settings.length > 0
                                        text: qsTr("Settings")
                                        onClicked: win.settings(board.modelData.settings)
                                    }
                                }
                            }
                        }
                    }
                }
            }

            // ── UPDATES: what is waiting, and what changed ────────────
            ColumnLayout {
                anchors.fill: parent
                visible: win.tab === "Updates"
                spacing: Theme.s4
                PageHead {
                    title: qsTr("Updates")
                    line: !win.updLoaded ? qsTr("Asking the mirrors what is new…")
                          : (win.updatesUnavailable ? (win.upd.error || qsTr("No update checker"))
                             : (win.updateCount === 0 ? qsTr("Up to date") : win.pl(win.updateCount, qsTr("update waiting"), qsTr("updates waiting")))
                               + qsTr(" · last upgrade %1").arg(win.when(win.upd.last_upgrade))
                               + qsTr(" · daily automatic updates %1").arg(win.upd.autoupdate === "enabled" ? qsTr("on") : qsTr("off")))
                    IceBtn { text: updProc.running ? qsTr("Checking…") : qsTr("Check now"); busy: updProc.running; onTapped: { win.kick(updProc); win.kick(histProc); } }
                    IceBtn { visible: UpdateReport.has && !UpdateReport.cardShown; text: qsTr("What changed"); onTapped: UpdateReport.reopen() }
                    IceBtn { text: qsTr("Install in Settings"); primary: win.updateCount > 0; onTapped: win.settings("updates") }
                }
                // WHAT CHANGED: the last finished update as one card (UpdateReport.qml; the same facts the toast gave once)
                Item {
                    id: whatChanged
                    objectName: "whatChanged"
                    Layout.fillWidth: true
                    visible: UpdateReport.cardShown
                    implicitHeight: visible ? wcCol.implicitHeight + 2 * Theme.s4 : 0
                    SetEtch { bleed: Theme.mxBleed; mx: Theme.mx; anchors.fill: parent; cut: Theme.instChamfer; edge: FaceKit.instLine; fill: FaceKit.a(Theme.swaVoid, 0.34) }
                    ColumnLayout {
                        id: wcCol
                        anchors { left: parent.left; right: parent.right; top: parent.top; margins: Theme.s4 }
                        spacing: Theme.s2
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Theme.s3
                            Text { renderType: Theme.textCrisp; text: qsTr("WHAT CHANGED"); color: Theme.swaWeaveGlow; font.family: Theme.fUi; font.pixelSize: Theme.tMicro; font.weight: Theme.wStrong; font.letterSpacing: 1.2 }
                            Text { renderType: Theme.textCrisp; Layout.fillWidth: true; elide: Text.ElideRight
                                textFormat: Text.PlainText
                                text: UpdateReport.has ? UpdateReport.title(UpdateReport.report) + " · " + win.when(UpdateReport.report.when) : ""
                                color: Theme.swaTextValue; font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: Font.DemiBold }
                            IceBtn { text: qsTr("Copy"); onTapped: win.copyText((UpdateReport.has ? UpdateReport.title(UpdateReport.report) + "\n" : "") + (UpdateReport.has ? UpdateReport.report.packages.map(function (p) { return p.name + " " + p.from + " -> " + p.to; }).join("\n") : "")) }
                            IceBtn { text: qsTr("Dismiss"); onTapped: UpdateReport.dismiss() }
                        }
                        Flow {
                            Layout.fillWidth: true
                            spacing: Theme.s2
                            Repeater {
                                model: UpdateReport.has ? UpdateReport.report.notable : []
                                delegate: ChipTag { required property var modelData; text: modelData.name + "  " + modelData.to; accent: modelData.why === "Kernel" }
                            }
                            ChipTag { visible: UpdateReport.has && UpdateReport.report.notable.length === 0; text: qsTr("Nothing notable — routine updates") }
                            ChipTag { visible: UpdateReport.has && UpdateReport.report.restart_needed
                                      text: UpdateReport.has && UpdateReport.report.kernel_restart_pending ? qsTr("Restart needed — the new kernel is not running yet") : qsTr("Restart needed — %1").arg(UpdateReport.has ? UpdateReport.report.restart_for.join(", ") : ""); accent: true }
                            ChipTag { visible: UpdateReport.has && !UpdateReport.report.restart_needed; text: qsTr("No restart needed") }
                        }
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s3
                    visible: win.updLoaded && !win.updatesUnavailable
                    ChipTag { visible: !!win.upd.kernel_restart_pending; text: qsTr("Restart to finish the last update (kernel %1 still running)").arg(win.upd.running_kernel || ""); accent: true }
                    ChipTag { visible: !!win.upd.restart_needed; text: qsTr("These updates need a restart afterwards"); accent: true }
                    ChipTag { visible: (win.upd.nyxus_count || 0) > 0; text: qsTr("%1 from the Nyxus channel").arg(win.upd.nyxus_count) }
                    ChipTag { text: win.upd.autoupdate === "enabled" ? qsTr("Snapshot before every update") : qsTr("Automatic updates are off"); on: win.upd.autoupdate === "enabled" }
                    Item { Layout.fillWidth: true }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: Theme.s4
                    // waiting packages
                    Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredWidth: 5
                        SetEtch { bleed: Theme.mxBleed; mx: Theme.mx; anchors.fill: parent; cut: Theme.instChamfer; edge: FaceKit.instLineSoft; fill: FaceKit.a(Theme.swaVoid, 0.34) }
                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: Theme.s3
                            spacing: Theme.s2
                            AppField {
                                id: updField
                                Layout.fillWidth: true
                                hint: qsTr("Filter packages  (Ctrl+F)")
                                onEdited: function (t) { win.updQuery = t; }
                                input.Keys.onDownPressed: function (e) { updList.forceActiveFocus(); e.accepted = true; }
                                input.Keys.onEscapePressed: function (e) { if (updField.text.length) { updField.text = ""; win.updQuery = ""; } else updList.forceActiveFocus(); e.accepted = true; }
                            }
                            ListView {
                                id: updList
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                clip: true
                                activeFocusOnTab: true
                                boundsBehavior: Flickable.StopAtBounds
                                model: win.updRows
                                property int sel: 0
                                currentIndex: sel
                                onCurrentIndexChanged: if (currentIndex >= 0) positionViewAtIndex(currentIndex, ListView.Contain)
                                Keys.onPressed: function (ev) {
                                    var n = win.updRows.length;
                                    if (ev.key === Qt.Key_Down) updList.sel = Math.min(n - 1, updList.sel + 1);
                                    else if (ev.key === Qt.Key_Up) updList.sel = Math.max(0, updList.sel - 1);
                                    else if (ev.key === Qt.Key_Home) updList.sel = 0;
                                    else if (ev.key === Qt.Key_End) updList.sel = n - 1;
                                    else if ((ev.modifiers & Qt.ControlModifier) && ev.key === Qt.Key_C && win.updRows[updList.sel]) win.copyText(win.pkgLine(win.updRows[updList.sel]));
                                    else if ((ev.key === Qt.Key_Menu || (ev.key === Qt.Key_F10 && (ev.modifiers & Qt.ShiftModifier))) && win.updRows[updList.sel]) win.pkgMenu(win.updRows[updList.sel]);
                                    else return;
                                    ev.accepted = true;
                                }
                                delegate: ListLine {
                                    required property var modelData
                                    required property int index
                                    width: updList.width - Theme.s3
                                    icon: modelData.restart ? "refresh" : (modelData.source === "nyxus" ? "star" : "box")
                                    title: modelData.name
                                    sub: modelData.from + "  →  " + modelData.to
                                    badge: modelData.restart ? qsTr("restart") : (modelData.kind === "major" ? qsTr("major") : "")
                                    value: modelData.source === "nyxus" ? "Nyxus" : ""
                                    warn: modelData.restart
                                    selected: updList.sel === index
                                    onClicked: function (m) { updList.forceActiveFocus(); updList.sel = index; }
                                    onMenu: { updList.sel = index; win.pkgMenu(modelData); }
                                }
                            }
                        }
                        ScrollRail { flick: updList; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom; anchors.topMargin: 44 }
                        Text {
                            renderType: Theme.textCrisp
                            anchors.centerIn: parent
                            width: parent.width - Theme.s8
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.WordWrap
                            visible: win.updLoaded && win.updRows.length === 0
                            text: win.updQuery.length ? qsTr("No waiting update matches “%1”.").arg(win.updQuery) : qsTr("Nothing is waiting. Everything installed is the newest version.")
                            color: FaceKit.instMuted
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tCaption
                        }
                    }
                    // history
                    Panel {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredWidth: 4
                        kicker: qsTr("HISTORY · LAST 90 DAYS")
                        trailing: win.histLoaded ? win.pl((win.hist.transactions || []).length, qsTr("change"), qsTr("changes")) : "…"
                        pipKind: win.histLoaded ? "ice" : "off"
                        Item {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            ListView {
                                id: histList
                                anchors.fill: parent
                                clip: true
                                boundsBehavior: Flickable.StopAtBounds
                                model: win.histRows
                                property string open: ""
                                delegate: Item {
                                    id: hr
                                    required property var modelData
                                    readonly property bool expanded: histList.open === hr.modelData.when
                                    width: histList.width - Theme.s3
                                    height: hrCol.implicitHeight + Theme.s2
                                    HoverHandler { id: hrHov }
                                    TapHandler { id: rfTap2; onTapped: histList.open = hr.expanded ? "" : hr.modelData.when }
                                    TapHandler { acceptedButtons: Qt.RightButton; onTapped: Menu.openAtPointer([{ label: qsTr("Copy this change"), icon: "clip", action: function () { win.copyText(win.txText(hr.modelData)); } }], null, win.when(hr.modelData.when), 0, 0) }
                                    RoseFace { plain: true; asRow: true; on: hr.expanded; pressed: rfTap2.pressed; hot: hrHov.hovered; rowLit: 0.2; anchors.fill: parent; radius: 5; color: hr.expanded ? FaceKit.instWashHot : (hrHov.hovered ? FaceKit.instWash : "transparent") }
                                    ColumnLayout {
                                        id: hrCol
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.top: parent.top
                                        anchors.margins: Theme.s2
                                        anchors.leftMargin: Theme.s3
                                        spacing: 1
                                        RowLayout {
                                            Layout.fillWidth: true
                                            Text {
                                                renderType: Theme.textCrisp
                                                Layout.fillWidth: true
                                                text: win.when(hr.modelData.when)
                                                color: Theme.swaTextValue
                                                font.family: Theme.fUi
                                                font.pixelSize: Theme.tLabel
                                            }
                                            Text {
                                                renderType: Theme.textCrisp
                                                text: win.txSummary(hr.modelData)
                                                color: hr.modelData.ok === false ? win.heatGlow : FaceKit.instMuted
                                                font.family: Theme.swaNum; font.features: Theme.swaTnum
                                                font.pixelSize: Theme.tMicro
                                            }
                                        }
                                        Text {
                                            renderType: Theme.textCrisp
                                            Layout.fillWidth: true
                                            text: hr.expanded ? win.txText(hr.modelData).split("\n").slice(1).join("\n") : win.txNames(hr.modelData)
                                            color: FaceKit.instDim
                                            font.family: hr.expanded ? Theme.swaNum : Theme.fUi; font.features: Theme.swaTnum
                                            font.pixelSize: Theme.tMicro
                                            wrapMode: Text.WordWrap
                                            maximumLineCount: hr.expanded ? 400 : 1
                                            elide: Text.ElideRight
                                        }
                                    }
                                }
                            }
                            ScrollRail { flick: histList; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom }
                        }
                    }
                }
            }

            // ── HEALTH: every check, its fix, what happens if you wait ─
            ColumnLayout {
                anchors.fill: parent
                visible: win.tab === "Health"
                spacing: Theme.s4
                PageHead {
                    title: qsTr("Health")
                    line: !win.healthLoaded ? qsTr("Running the checks…") : (win.healthUnavailable ? (win.health.error || qsTr("nyxus-doctor is not available"))
                          : qsTr("%1 fine · %2 to look at · %3 failing · %4 check").arg(win.healthOk).arg(win.healthWarn).arg(win.healthFail).arg(win.health.full ? qsTr("full") : qsTr("quick")))
                    AppSeg {
                        small: true
                        options: [{ value: false, label: qsTr("All") }, { value: true, label: qsTr("Problems") }]
                        value: win.healthOnlyProblems
                        onSelected: function (v) { win.healthOnlyProblems = v; }
                    }
                    IceBtn { text: qsTr("Run again"); busy: healthProc.running && !win.healthFullRun; onTapped: win.runHealth(false) }
                    IceBtn { text: qsTr("Full check"); busy: healthProc.running && win.healthFullRun; onTapped: win.runHealth(true) }
                }
                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    SetEtch { bleed: Theme.mxBleed; mx: Theme.mx; anchors.fill: parent; cut: Theme.instChamfer; edge: FaceKit.instLineSoft; fill: FaceKit.a(Theme.swaVoid, 0.34) }
                    ListView {
                        id: healthList
                        anchors.fill: parent
                        anchors.margins: Theme.s3
                        clip: true
                        activeFocusOnTab: true
                        boundsBehavior: Flickable.StopAtBounds
                        model: win.healthRows
                        property int sel: 0
                        currentIndex: sel
                        onCurrentIndexChanged: if (currentIndex >= 0) positionViewAtIndex(currentIndex, ListView.Contain)
                        Keys.onPressed: function (ev) {
                            var n = win.healthRows.length, r = win.healthRows[healthList.sel];
                            if (ev.key === Qt.Key_Down) healthList.sel = Math.min(n - 1, healthList.sel + 1);
                            else if (ev.key === Qt.Key_Up) healthList.sel = Math.max(0, healthList.sel - 1);
                            else if (ev.key === Qt.Key_Home) healthList.sel = 0;
                            else if (ev.key === Qt.Key_End) healthList.sel = n - 1;
                            else if ((ev.modifiers & Qt.ControlModifier) && ev.key === Qt.Key_C && r) win.copyText(win.checkText(r));
                            else if ((ev.key === Qt.Key_Menu || (ev.key === Qt.Key_F10 && (ev.modifiers & Qt.ShiftModifier))) && r) win.checkMenu(r);
                            else return;
                            ev.accepted = true;
                        }
                        delegate: Item {
                            id: hcr
                            required property var modelData
                            required property int index
                            readonly property string lv: String(hcr.modelData.level || hcr.modelData.status).toLowerCase()
                            width: healthList.width - Theme.s3
                            height: hcCol.implicitHeight + Theme.s4
                            HoverHandler { id: hcHov }
                            TapHandler { id: rfTap3; onTapped: { healthList.forceActiveFocus(); healthList.sel = hcr.index; } }
                            TapHandler { acceptedButtons: Qt.RightButton; onTapped: { healthList.sel = hcr.index; win.checkMenu(hcr.modelData); } }
                            RoseFace {
                                plain: true; asRow: true; on: healthList.sel === hcr.index; pressed: rfTap3.pressed; hot: hcHov.hovered; rowLit: healthList.activeFocus ? 0.5 : 0.28
                                anchors.fill: parent
                                anchors.topMargin: 1
                                anchors.bottomMargin: 1
                                radius: 5
                                color: healthList.sel === hcr.index ? FaceKit.instWashHot : (hcHov.hovered ? FaceKit.instWash : "transparent")
                                border.width: healthList.sel === hcr.index && healthList.activeFocus ? 1 : 0
                                border.color: win.iceFocus
                            }
                            GlyphIcon {
                                id: hcIcon
                                x: Theme.s3
                                y: Theme.s3
                                size: 14
                                name: hcr.lv === "ok" || hcr.lv === "pass" ? "check" : (hcr.lv === "fail" ? "warn" : "info")
                                color: hcr.lv === "fail" ? Theme.swaDangerMi : (hcr.lv === "warn" ? win.heat : Theme.swaOkMi)
                            }
                            ColumnLayout {
                                id: hcCol
                                anchors.left: hcIcon.right
                                anchors.leftMargin: Theme.s3
                                anchors.right: parent.right
                                anchors.rightMargin: Theme.s4
                                anchors.top: parent.top
                                anchors.topMargin: Theme.s2
                                spacing: 1
                                RowLayout {
                                    Layout.fillWidth: true
                                    Text {
                                        renderType: Theme.textCrisp
                                        textFormat: Text.PlainText
                                        text: String(hcr.modelData.name || "")
                                        color: Theme.swaTextValue
                                        font.family: Theme.fUi
                                        font.pixelSize: Theme.tLabel
                                        font.weight: hcr.lv === "ok" || hcr.lv === "pass" ? Font.Normal : Theme.wStrong
                                    }
                                    Text {
                                        renderType: Theme.textCrisp
                                        visible: String(hcr.modelData.service) === "True"
                                        text: qsTr("service")
                                        color: FaceKit.instDim
                                        font.family: Theme.fUi
                                        font.pixelSize: Theme.tMicro
                                    }
                                    Item { Layout.fillWidth: true }
                                }
                                Text {
                                    renderType: Theme.textCrisp
                                    Layout.fillWidth: true
                                    text: String(hcr.modelData.detail || "")
                                    color: FaceKit.instMuted
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tCaption
                                    wrapMode: Text.Wrap
                                }
                                Text {
                                    renderType: Theme.textCrisp
                                    Layout.fillWidth: true
                                    visible: String(hcr.modelData.fix || "").length > 0 && hcr.lv !== "ok"
                                    text: qsTr("Fix: %1").arg(hcr.modelData.fix || "")
                                    color: win.iceInteractive
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tCaption
                                    wrapMode: Text.Wrap
                                }
                                Text {
                                    renderType: Theme.textCrisp
                                    Layout.fillWidth: true
                                    visible: String(hcr.modelData.if_ignored || "").length > 0
                                    text: qsTr("If you wait: %1").arg(hcr.modelData.if_ignored || "")
                                    color: win.heatGlow
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tCaption
                                    wrapMode: Text.Wrap
                                }
                            }
                        }
                    }
                    ScrollRail { flick: healthList; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom }
                }
            }

            // ── BACKUP: runs, snapshots, the log ─────────────────────
            ColumnLayout {
                anchors.fill: parent
                visible: win.tab === "Backup"
                spacing: Theme.s4
                PageHead {
                    title: qsTr("Backup")
                    line: !win.bkLoaded ? qsTr("Reading the backup record…")
                          : (win.backupHadRun ? qsTr("Last backup %1 · %2 · %3 files → %4").arg(win.when(win.lastRun.when)).arg(win.bytes(win.lastRun.bytes))
                                                  .arg(Number(win.lastRun.files || 0).toLocaleString(Qt.locale(), "f", 0)).arg((win.lastRun.targets || []).join(", "))
                             : (win.backupUnavailable ? qsTr("No off-disk backup tool on this machine") : qsTr("No backup has run yet")))
                    IceBtn { text: qsTr("Back up in Settings"); primary: !win.backupHadRun || !win.backupLastOk; onTapped: win.settings("backup") }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredHeight: 3
                    spacing: Theme.s4
                    Panel {
                        id: runsPanel
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredWidth: 3
                        kicker: qsTr("RUNS")
                        trailing: win.bkRuns.length ? qsTr("%1 · %2 ok").arg(win.bkRuns.length).arg(win.bkRuns.filter(function (r) { return r.ok; }).length) : ""
                        pipKind: win.backupHadRun ? (win.backupLastOk ? "ice" : "amber") : "off"
                        Text {
                            renderType: Theme.textCrisp
                            Layout.fillWidth: true
                            visible: win.bkLoaded && win.bkRuns.length === 0
                            text: win.backupUnavailable ? qsTr("There is no off-disk backup tool on this machine.") : qsTr("No backup has run yet. Settings › Backup starts one and sets where it goes; every run then shows here with its size.")
                            color: FaceKit.instMuted
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tCaption
                            wrapMode: Text.WordWrap
                        }
                        // bars: one per run, height = data moved, copper when the run failed
                        Item {
                            Layout.fillWidth: true
                            Layout.preferredHeight: 92
                            visible: win.bkRuns.length > 0
                            readonly property real peak: Math.max(1, Math.max.apply(null, win.bkRuns.map(function (r) { return Number(r.bytes) || 0; }).concat([1])))
                            Row {
                                anchors.fill: parent
                                spacing: Theme.s1
                                Repeater {
                                    model: win.bkRuns.slice(-24)
                                    Item {
                                        id: bar
                                        required property var modelData
                                        width: Math.max(6, (parent.width - 3 * 23) / Math.max(1, Math.min(24, win.bkRuns.length)))
                                        height: parent.height
                                        HoverHandler { id: barHov }
                                        SetTooltip { mx: Theme.mx; visible: barHov.hovered; side: "above"; text: win.when(bar.modelData.when) + " · " + win.bytes(bar.modelData.bytes) + (bar.modelData.ok ? "" : qsTr(" · failed")); y: -height - 6; z: 100 }
                                        Rectangle { property color swaInk: bar.modelData.ok ? (barHov.hovered ? win.iceInteractive : Theme.swaFill(win.iceInteractive, 0.6)) : win.heat; SwaPool {}
                                            anchors.bottom: parent.bottom
                                            width: parent.width
                                            height: Math.max(3, parent.height * (Number(bar.modelData.bytes) || 0) / bar.parent.parent.peak)
                                            radius: 2
                                            color: Theme.mxBleed ? "transparent" : bar.modelData.ok ? (barHov.hovered ? win.iceInteractive : Theme.soften(win.iceInteractive, 0.6)) : win.heat
                                        }
                                    }
                                }
                            }
                        }
                        Item {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            ListView {
                                id: runList
                                anchors.fill: parent
                                clip: true
                                boundsBehavior: Flickable.StopAtBounds
                                model: win.bkRuns.slice().reverse()
                                delegate: StatLine {
                                    required property var modelData
                                    width: runList.width - Theme.s3
                                    label: win.when(modelData.when)
                                    value: (modelData.ok ? "" : qsTr("FAILED · ")) + win.bytes(modelData.bytes) + " · " + Number(modelData.files || 0).toLocaleString(Qt.locale(), "f", 0) + qsTr(" files · ") + (modelData.sets || []).join("+")
                                    tone: modelData.ok ? Theme.swaTextValue : win.heatGlow
                                }
                            }
                            ScrollRail { flick: runList; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom }
                        }
                    }
                    Panel {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredWidth: 2
                        kicker: qsTr("SNAPSHOTS")
                        trailing: win.snaps.length ? String(win.snaps.length) : ""
                        pipKind: win.snaps.length ? "ice" : "off"
                        Text {
                            renderType: Theme.textCrisp
                            Layout.fillWidth: true
                            visible: win.snaps.length === 0
                            text: win.bk.snapshots_error ? qsTr("%1 Snapshots are still taken before and after every update; Settings › Backup lists and restores them.").arg(win.bk.snapshots_error)
                                                         : qsTr("No snapshots yet.")
                            color: FaceKit.instMuted
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tCaption
                            wrapMode: Text.WordWrap
                        }
                        Repeater {
                            model: win.snaps.slice(-12).reverse()
                            StatLine {
                                required property var modelData
                                label: "#" + modelData.number + " · " + modelData.config
                                value: win.when(modelData.date) + (modelData.description ? " · " + modelData.description : "")
                            }
                        }
                        Item { Layout.fillHeight: true }
                        IceBtn { text: qsTr("Snapshots in Settings"); onTapped: win.settings("backup") }
                    }
                }
                Panel {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Layout.preferredHeight: 2
                    kicker: qsTr("BACKUP LOG")
                    trailing: (win.bkStatus && win.bkStatus.log) ? String(win.bkStatus.log) : ""
                    Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Flickable {
                            id: logFlick
                            anchors.fill: parent
                            clip: true
                            contentWidth: width
                            contentHeight: logText.implicitHeight
                            boundsBehavior: Flickable.StopAtBounds
                            Component.onCompleted: contentY = Math.max(0, contentHeight - height)
                            TextEdit {
                                renderType: Theme.textCrisp
                                id: logText
                                width: parent.width - Theme.s4
                                readOnly: true
                                selectByMouse: true
                                text: (win.bk.log_tail || []).join("\n") || qsTr("The log is empty.")
                                color: FaceKit.instMuted
                                font.family: Theme.swaNum; font.features: Theme.swaTnum
                                font.pixelSize: Theme.tMicro
                                wrapMode: TextEdit.WrapAnywhere
                                FieldMenu { target: logText }
                            }
                        }
                        ScrollRail { flick: logFlick; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom }
                    }
                }
            }

            // ── PROTECTION: definitions, the last scan, the vault queue, history ──
            ColumnLayout {
                anchors.fill: parent
                visible: win.tab === "Protection"
                spacing: Theme.s4
                PageHead {
                    title: qsTr("Protection")
                    line: !win.protLoaded ? qsTr("Asking the scanner…")
                          : (win.hemeraUnavailable ? (win.prot.error || qsTr("The scanner is not installed on this machine"))
                             : (win.quarantineCount > 0 ? win.pl(win.quarantineCount, qsTr("file held for your decision"), qsTr("files held for your decision")) : qsTr("Nothing is held"))
                               + (win.lastScan ? qsTr(" · last scan %1").arg(win.when(win.lastScan.finished)) : qsTr(" · never scanned"))
                               + (win.defs.present ? qsTr(" · definitions %1").arg(win.defAge) : qsTr(" · no definitions")))
                    IceBtn { text: protProc.running ? qsTr("Checking…") : qsTr("Check now"); busy: protProc.running; onTapped: win.kick(protProc) }
                    IceBtn { text: qsTr("Scan in Settings"); primary: win.protLoaded && !win.lastScan; onTapped: win.settings("security") }
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s4
                    Panel {
                        Layout.preferredWidth: 2
                        Layout.preferredHeight: 112
                        kicker: qsTr("DEFINITIONS")
                        trailing: !win.protLoaded ? "…" : (win.defs.present ? qsTr("installed") : qsTr("missing"))
                        pipKind: win.defs.present ? ((win.defs.days || 0) > 7 ? "amber" : "ice") : "off"
                        StatLine { label: qsTr("Age"); value: win.defs.present ? win.defAge : "—"; tone: (win.defs.days || 0) > 7 ? win.heatGlow : Theme.swaTextValue }
                        StatLine { label: qsTr("Newest"); value: win.defs.newest ? win.when(win.defs.newest) : "—" }
                        StatLine { label: qsTr("Signature files"); value: String(win.n(win.defs.files)) }
                    }
                    Panel {
                        Layout.preferredWidth: 3
                        Layout.preferredHeight: 112
                        kicker: qsTr("LAST SCAN")
                        trailing: win.lastScan ? (String(win.lastScan.kind || "") + (win.lastScan.partial ? qsTr(" · partial") : "")) : ""
                        pipKind: !win.lastScan ? "off" : (Number(win.lastScan.findings) > 0 ? "amber" : "ice")
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Theme.s6
                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.preferredWidth: 1
                                spacing: Theme.s2
                                StatLine { label: qsTr("Finished"); value: win.lastScan ? win.when(win.lastScan.finished) : qsTr("never") }
                                StatLine { label: qsTr("Took"); value: win.lastScan ? win.span(win.lastScan.finished - win.lastScan.started) : "—" }
                                StatLine { label: qsTr("Files checked"); value: win.lastScan ? win.num(win.lastScan.files) : "—" }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.preferredWidth: 1
                                spacing: Theme.s2
                                StatLine { label: qsTr("Found"); value: win.lastScan ? win.num(win.lastScan.findings) : "—"; tone: win.lastScan && win.lastScan.findings > 0 ? win.heatGlow : Theme.swaTextValue; strong: !!(win.lastScan && win.lastScan.findings > 0) }
                                StatLine { label: qsTr("Isolated"); value: win.lastScan ? win.num(win.lastScan.isolated) : "—" }
                                StatLine { label: qsTr("Could not read"); value: win.lastScan ? win.num(win.lastScan.unreadable) : "—" }
                            }
                        }
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: Theme.s4
                    // the vault queue — the one place a person decides
                    Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredWidth: 3
                        SetEtch { bleed: Theme.mxBleed; mx: Theme.mx; anchors.fill: parent; cut: Theme.instChamfer; edge: FaceKit.instLineSoft; fill: FaceKit.a(Theme.swaVoid, 0.34) }
                        ColumnLayout {
                            anchors.fill: parent
                            anchors.margins: Theme.s3
                            spacing: Theme.s2
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: Theme.s3
                                AppField {
                                    id: vaultField
                                    Layout.fillWidth: true
                                    hint: qsTr("Filter held files — name, folder or threat  (Ctrl+F)")
                                    onEdited: function (t) { win.vaultQuery = t; }
                                    input.Keys.onDownPressed: function (e) { vaultList.forceActiveFocus(); e.accepted = true; }
                                    input.Keys.onEscapePressed: function (e) { if (vaultField.text.length) { vaultField.text = ""; win.vaultQuery = ""; } else vaultList.forceActiveFocus(); e.accepted = true; }
                                }
                                Text {
                                    renderType: Theme.textCrisp
                                    text: win.vaultQuery.length ? qsTr("%1 of %2").arg(win.vaultRows.length).arg(win.vault.length) : win.pl(win.vault.length, qsTr("file"), qsTr("files"))
                                    color: FaceKit.instMuted
                                    font.family: Theme.swaNum; font.features: Theme.swaTnum
                                    font.pixelSize: Theme.tMicro
                                }
                            }
                            ListView {
                                id: vaultList
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                clip: true
                                activeFocusOnTab: true
                                boundsBehavior: Flickable.StopAtBounds
                                model: win.vaultRows
                                property int sel: 0
                                currentIndex: sel
                                onCurrentIndexChanged: if (currentIndex >= 0) positionViewAtIndex(currentIndex, ListView.Contain)
                                Keys.onPressed: function (ev) {
                                    var n = win.vaultRows.length, r = win.vaultRows[vaultList.sel];
                                    if (ev.key === Qt.Key_Down) vaultList.sel = Math.min(n - 1, vaultList.sel + 1);
                                    else if (ev.key === Qt.Key_Up) vaultList.sel = Math.max(0, vaultList.sel - 1);
                                    else if (ev.key === Qt.Key_PageDown) vaultList.sel = Math.min(n - 1, vaultList.sel + 8);
                                    else if (ev.key === Qt.Key_PageUp) vaultList.sel = Math.max(0, vaultList.sel - 8);
                                    else if (ev.key === Qt.Key_Home) vaultList.sel = 0;
                                    else if (ev.key === Qt.Key_End) vaultList.sel = n - 1;
                                    else if ((ev.modifiers & Qt.ControlModifier) && ev.key === Qt.Key_C && r) win.copyText(win.vaultText(r));
                                    else if ((ev.key === Qt.Key_Menu || (ev.key === Qt.Key_F10 && (ev.modifiers & Qt.ShiftModifier))) && r) win.vaultMenu(r);
                                    else if (ev.key === Qt.Key_Delete && r) win.vaultDo(r, "delete");
                                    else if (ev.key === Qt.Key_K && r) win.vaultDo(r, "keep");
                                    else if (ev.key === Qt.Key_R && !(ev.modifiers & Qt.ControlModifier) && r) win.vaultDo(r, "restore");
                                    else if ((ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) && r) win.vaultDetails(r);
                                    else return;
                                    ev.accepted = true;
                                }
                                delegate: ListLine {
                                    id: vrow
                                    required property var modelData
                                    required property int index
                                    width: vaultList.width - Theme.s3
                                    icon: "shield"
                                    title: win.baseName(modelData.origin)
                                    sub: String(modelData.signature || qsTr("unknown threat")) + "  ·  " + win.shortDir(modelData.origin)
                                    value: win.bytes(modelData.size)
                                    badge: modelData.state === "kept" ? qsTr("kept") : ""
                                    warn: modelData.state !== "kept"
                                    selected: vaultList.sel === index
                                    onClicked: function (m) { vaultList.forceActiveFocus(); vaultList.sel = index; }
                                    onDoubleClicked: win.vaultDetails(modelData)
                                    onMenu: { vaultList.sel = index; win.vaultMenu(modelData); }
                                    // drag a held file's record out as text (the file itself stays isolated)
                                    DragHandler {
                                        id: vdrag
                                        target: null
                                        onActiveChanged: if (active) vrow.Drag.active = true; else vrow.Drag.active = false
                                    }
                                    Drag.dragType: Drag.Automatic
                                    Drag.supportedActions: Qt.CopyAction
                                    Drag.mimeData: ({ "text/plain": win.vaultText(vrow.modelData) })
                                }
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: Theme.s3
                                visible: win.vaultRows.length > 0
                                Text {
                                    renderType: Theme.textCrisp
                                    Layout.fillWidth: true
                                    text: win.vaultRows[vaultList.sel] ? qsTr("Held %1").arg(win.when(win.vaultRows[vaultList.sel].quarantined_at)) : ""
                                    color: FaceKit.instDim
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tMicro
                                    elide: Text.ElideRight
                                }
                                IceBtn { text: qsTr("Details"); onTapped: { if (win.vaultRows[vaultList.sel]) win.vaultDetails(win.vaultRows[vaultList.sel]); } }
                                IceBtn { text: qsTr("Keep"); onTapped: { if (win.vaultRows[vaultList.sel]) win.vaultDo(win.vaultRows[vaultList.sel], "keep"); } }
                                IceBtn { text: qsTr("Restore…"); onTapped: { if (win.vaultRows[vaultList.sel]) win.vaultDo(win.vaultRows[vaultList.sel], "restore"); } }
                                IceBtn { text: qsTr("Delete…"); onTapped: { if (win.vaultRows[vaultList.sel]) win.vaultDo(win.vaultRows[vaultList.sel], "delete"); } }
                            }
                        }
                        ScrollRail { flick: vaultList; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom; anchors.topMargin: 44; anchors.bottomMargin: 40 }
                        Text {
                            renderType: Theme.textCrisp
                            anchors.centerIn: parent
                            width: parent.width - Theme.s8
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.WordWrap
                            visible: win.protLoaded && win.vaultRows.length === 0
                            text: win.hemeraUnavailable ? qsTr("The scanner is not installed, so nothing can be held.")
                                  : (win.vaultQuery.length ? qsTr("No held file matches “%1”.").arg(win.vaultQuery) : qsTr("Nothing is held. When a scan finds something it waits here for you — it is never deleted on its own."))
                            color: FaceKit.instMuted
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tCaption
                        }
                    }
                    Panel {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredWidth: 2
                        kicker: qsTr("HISTORY")
                        trailing: win.protLoaded ? win.pl((win.prot.history || []).length, qsTr("event"), qsTr("events")) : "…"
                        pipKind: win.protLoaded ? "ice" : "off"
                        Item {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            ListView {
                                id: protHist
                                anchors.fill: parent
                                clip: true
                                boundsBehavior: Flickable.StopAtBounds
                                model: win.protHistory
                                delegate: ListLine {
                                    required property var modelData
                                    width: protHist.width - Theme.s3
                                    icon: modelData.event === "quarantine" ? "shield" : (modelData.event === "scan-complete" ? "check" : "info")
                                    title: win.protEventTitle(modelData)
                                    sub: win.when(modelData.ts) + (modelData.signature ? "  ·  " + modelData.signature : "")
                                    onMenu: Menu.openAtPointer([{ label: qsTr("Copy this event"), icon: "clip", action: function () { win.copyText(win.protEventTitle(modelData) + " — " + win.when(modelData.ts) + (modelData.origin ? "\n" + modelData.origin : "")); } }], null, qsTr("Protection history"), 0, 0)
                                }
                            }
                            ScrollRail { flick: protHist; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom }
                        }
                    }
                }
            }

            // ── RELIABILITY: fourteen days, what happened on each ─────────
            ColumnLayout {
                anchors.fill: parent
                visible: win.tab === "Reliability"
                spacing: Theme.s4
                PageHead {
                    title: qsTr("Reliability")
                    line: !win.relLoaded ? qsTr("Reading the last two weeks…")
                          : (win.today ? qsTr("Today %1 / 10").arg(win.today.score) : qsTr("No record"))
                            + qsTr(" · %1 in 14 days").arg(win.pl(win.relCrashes, qsTr("crash"), qsTr("crashes")))
                            + ((win.rel.failed_units || []).length ? qsTr(" · %1").arg(win.pl(win.rel.failed_units.length, qsTr("service failed"), qsTr("services failed"))) : "")
                            + (win.rel.journal_persistent === false ? qsTr(" · the log is not kept across restarts") : "")
                    IceBtn { visible: win.relDay.length > 0; text: qsTr("All 14 days"); onTapped: win.relDay = "" }
                    IceBtn { text: qsTr("Day's error log"); onTapped: win.showJournal(win.relDay.length ? win.relDay : (win.today ? win.today.day : "")) }
                    IceBtn { text: relProc.running ? qsTr("Reading…") : qsTr("Read again"); busy: relProc.running; onTapped: win.kick(relProc) }
                }
                Panel {
                    Layout.fillWidth: true
                    Layout.preferredHeight: 150
                    kicker: qsTr("STABILITY · 14 DAYS")
                    trailing: win.relDay.length ? Qt.formatDate(new Date(win.relDay + "T12:00:00"), "dddd d MMMM") : qsTr("tap a day")
                    pipKind: win.relLoaded ? (win.relCrashes > 0 ? "amber" : "ice") : "off"
                    Item {
                        id: chart
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        readonly property var days: win.rel.days || []
                        Row {
                            anchors.fill: parent
                            spacing: 4
                            Repeater {
                                model: chart.days
                                Item {
                                    id: dayCol
                                    required property var modelData
                                    readonly property bool picked: win.relDay === dayCol.modelData.day
                                    readonly property bool bad: dayCol.modelData.crashes > 0 || dayCol.modelData.kernel > 0
                                    width: Math.max(18, (chart.width - 4 * (chart.days.length - 1)) / Math.max(1, chart.days.length))
                                    height: chart.height
                                    HoverHandler { id: dayHov }
                                    TapHandler { id: rfTap4; onTapped: { win.relDay = dayCol.picked ? "" : dayCol.modelData.day; evList.forceActiveFocus(); } }
                                    TapHandler { acceptedButtons: Qt.RightButton; onTapped: Menu.openAtPointer([
                                        { label: qsTr("Show only this day"), icon: "log", action: function () { win.relDay = dayCol.modelData.day; } },
                                        { label: qsTr("Error log for this day"), icon: "info", action: function () { win.showJournal(dayCol.modelData.day); } },
                                        { label: qsTr("Copy this day"), icon: "clip", action: function () { win.copyText(win.dayText(dayCol.modelData)); } }
                                    ], null, dayCol.modelData.day, 0, 0) }
                                    SetTooltip { mx: Theme.mx; visible: dayHov.hovered; side: "above"; text: win.dayText(dayCol.modelData); y: -height - 6; z: 100 }
                                    RoseFace {
                                        plain: true; asRow: true; on: dayCol.picked; pressed: rfTap4.pressed; hot: dayHov.hovered; rowLit: 0.25
                                        anchors.fill: parent
                                        radius: 4
                                        color: dayCol.picked ? FaceKit.instWashHot : (dayHov.hovered ? FaceKit.instWash : "transparent")
                                    }
                                    // the score bar (0–10)
                                    Rectangle { property color swaInk: dayCol.bad ? win.heat : Theme.swaFill(win.iceInteractive, dayCol.picked || dayHov.hovered ? 0.95 : (dayCol.modelData.errors > 0 ? 0.42 : 0.62)); SwaPool {}
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        anchors.bottom: dayLab.top
                                        anchors.bottomMargin: 3
                                        width: Math.min(22, parent.width - 6)
                                        height: Math.max(3, (parent.height - 22) * Math.max(0, Math.min(10, Number(dayCol.modelData.score) || 0)) / 10)
                                        radius: 2
                                        color: Theme.mxBleed ? "transparent" : dayCol.bad ? win.heat : Theme.soften(win.iceInteractive, dayCol.picked || dayHov.hovered ? 0.95 : (dayCol.modelData.errors > 0 ? 0.42 : 0.62))
                                    }
                                    // a mark for an update that day
                                    Rectangle {
                                        visible: dayCol.modelData.updates > 0
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        y: 2
                                        width: 5; height: 5; radius: 3
                                        color: FaceKit.instMuted
                                    }
                                    Text {
                                        id: dayLab
                                        renderType: Theme.textCrisp
                                        anchors.bottom: parent.bottom
                                        anchors.horizontalCenter: parent.horizontalCenter
                                        text: Qt.formatDate(new Date(dayCol.modelData.day + "T12:00:00"), "d")
                                        color: dayCol.picked ? Theme.swaTextValue : FaceKit.instDim
                                        font.family: Theme.swaNum; font.features: Theme.swaTnum
                                        font.pixelSize: Theme.tMicro
                                    }
                                }
                            }
                        }
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: Theme.s4
                    Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredWidth: 3
                        SetEtch { bleed: Theme.mxBleed; mx: Theme.mx; anchors.fill: parent; cut: Theme.instChamfer; edge: FaceKit.instLineSoft; fill: FaceKit.a(Theme.swaVoid, 0.34) }
                        ListView {
                            id: evList
                            anchors.fill: parent
                            anchors.margins: Theme.s3
                            clip: true
                            activeFocusOnTab: true
                            boundsBehavior: Flickable.StopAtBounds
                            model: win.relRows
                            property int sel: 0
                            currentIndex: sel
                            onCurrentIndexChanged: if (currentIndex >= 0) positionViewAtIndex(currentIndex, ListView.Contain)
                            Keys.onPressed: function (ev) {
                                var n = win.relRows.length, r = win.relRows[evList.sel];
                                if (ev.key === Qt.Key_Down) evList.sel = Math.min(n - 1, evList.sel + 1);
                                else if (ev.key === Qt.Key_Up) evList.sel = Math.max(0, evList.sel - 1);
                                else if (ev.key === Qt.Key_PageDown) evList.sel = Math.min(n - 1, evList.sel + 8);
                                else if (ev.key === Qt.Key_PageUp) evList.sel = Math.max(0, evList.sel - 8);
                                else if (ev.key === Qt.Key_Home) evList.sel = 0;
                                else if (ev.key === Qt.Key_End) evList.sel = n - 1;
                                else if ((ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) && r) win.evOpen(r);
                                else if ((ev.modifiers & Qt.ControlModifier) && ev.key === Qt.Key_C && r) win.copyText(win.evText(r));
                                else if ((ev.key === Qt.Key_Menu || (ev.key === Qt.Key_F10 && (ev.modifiers & Qt.ShiftModifier))) && r) win.evMenu(r);
                                else return;
                                ev.accepted = true;
                            }
                            delegate: ListLine {
                                required property var modelData
                                required property int index
                                width: evList.width - Theme.s3
                                icon: modelData.kind === "crash" ? "warn" : (modelData.kind === "update" ? "dl" : (modelData.kind === "boot" ? "refresh" : "info"))
                                title: String(modelData.title || "")
                                sub: win.when(modelData.t) + (modelData.detail ? "  ·  " + modelData.detail : "")
                                badge: modelData.kind === "crash" ? qsTr("crash") : (modelData.level >= 2 ? qsTr("critical") : "")
                                warn: modelData.level >= 2
                                selected: evList.sel === index
                                onClicked: function (m) { evList.forceActiveFocus(); evList.sel = index; }
                                onDoubleClicked: win.evOpen(modelData)
                                onMenu: { evList.sel = index; win.evMenu(modelData); }
                            }
                        }
                        ScrollRail { flick: evList; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom }
                        Text {
                            renderType: Theme.textCrisp
                            anchors.centerIn: parent
                            width: parent.width - Theme.s8
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.WordWrap
                            visible: win.relLoaded && win.relRows.length === 0
                            text: win.relDay.length ? qsTr("Nothing was recorded that day.") : qsTr("Nothing recorded in the last 14 days.")
                            color: FaceKit.instMuted
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tCaption
                        }
                    }
                    Panel {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredWidth: 2
                        kicker: win.relDay.length ? qsTr("THAT DAY") : qsTr("14 DAYS")
                        pipKind: win.relLoaded ? "ice" : "off"
                        StatLine { label: qsTr("Programs that stopped"); value: String(win.relSum.crashes); tone: win.relSum.crashes > 0 ? win.heatGlow : Theme.swaTextValue; strong: win.relSum.crashes > 0 }
                        StatLine { label: qsTr("Kernel criticals"); value: String(win.relSum.kernel); tone: win.relSum.kernel > 0 ? win.heatGlow : Theme.swaTextValue }
                        StatLine { label: qsTr("Error messages"); value: win.num(win.relSum.errors) }
                        StatLine { label: qsTr("Days with updates"); value: String(win.relSum.updates) }
                        StatLine { label: qsTr("Restarts kept in the log"); value: String(win.n(win.rel.boots_kept)) }
                        Text {
                            renderType: Theme.textCrisp
                            Layout.fillWidth: true
                            Layout.topMargin: Theme.s2
                            text: qsTr("SERVICES THAT FAILED")
                            color: FaceKit.instDim
                            font.family: Theme.swaNum; font.features: Theme.swaTnum
                            font.pixelSize: Theme.instTLabel
                            font.letterSpacing: 0.12 * Theme.instTLabel
                        }
                        Text {
                            renderType: Theme.textCrisp
                            Layout.fillWidth: true
                            visible: (win.rel.failed_units || []).length === 0
                            text: win.relLoaded ? qsTr("None — every service that should be running is.") : "…"
                            color: FaceKit.instMuted
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tCaption
                            wrapMode: Text.WordWrap
                        }
                        Repeater {
                            model: (win.rel.failed_units || []).slice(0, 6)
                            StatLine {
                                required property var modelData
                                label: String(modelData.unit || modelData.name || modelData)
                                value: String(modelData.result || modelData.state || qsTr("failed"))
                                tone: win.heatGlow
                            }
                        }
                        Item { Layout.fillHeight: true }
                        IceBtn { text: qsTr("Health checks"); onTapped: win.tab = "Health" }
                    }
                }
            }

            // ── SECURITY: the posture, and what is listening ──────────────
            ColumnLayout {
                anchors.fill: parent
                visible: win.tab === "Security"
                spacing: Theme.s4
                PageHead {
                    title: qsTr("Security")
                    line: !win.secLoaded ? qsTr("Reading the protections…")
                          : (win.secOpen === 0 ? qsTr("Every protection that can be on is on") : win.pl(win.secOpen, qsTr("protection is off"), qsTr("protections are off")))
                            + qsTr(" · %1 open to the network").arg(win.pl(win.netPorts.length, qsTr("port"), qsTr("ports")))
                    IceBtn { text: secProc.running ? qsTr("Reading…") : qsTr("Read again"); busy: secProc.running; onTapped: win.kick(secProc) }
                    IceBtn { text: qsTr("Security settings"); primary: win.secOpen > 0; onTapped: win.settings("security") }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    spacing: Theme.s4
                    Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredWidth: 3
                        SetEtch { bleed: Theme.mxBleed; mx: Theme.mx; anchors.fill: parent; cut: Theme.instChamfer; edge: FaceKit.instLineSoft; fill: FaceKit.a(Theme.swaVoid, 0.34) }
                        ListView {
                            id: secList
                            anchors.fill: parent
                            anchors.margins: Theme.s3
                            clip: true
                            activeFocusOnTab: true
                            boundsBehavior: Flickable.StopAtBounds
                            model: win.secRows
                            property int sel: 0
                            currentIndex: sel
                            onCurrentIndexChanged: if (currentIndex >= 0) positionViewAtIndex(currentIndex, ListView.Contain)
                            Keys.onPressed: function (ev) {
                                var n = win.secRows.length, r = win.secRows[secList.sel];
                                if (ev.key === Qt.Key_Down) secList.sel = Math.min(n - 1, secList.sel + 1);
                                else if (ev.key === Qt.Key_Up) secList.sel = Math.max(0, secList.sel - 1);
                                else if (ev.key === Qt.Key_Home) secList.sel = 0;
                                else if (ev.key === Qt.Key_End) secList.sel = n - 1;
                                else if ((ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) && r && r.settings) win.settings(r.settings);
                                else if ((ev.modifiers & Qt.ControlModifier) && ev.key === Qt.Key_C && r) win.copyText(win.secText(r));
                                else if ((ev.key === Qt.Key_Menu || (ev.key === Qt.Key_F10 && (ev.modifiers & Qt.ShiftModifier))) && r) win.secMenu(r);
                                else return;
                                ev.accepted = true;
                            }
                            delegate: Item {
                                id: srow
                                required property var modelData
                                required property int index
                                width: secList.width - Theme.s3
                                height: srCol.implicitHeight + Theme.s4
                                HoverHandler { id: srHov }
                                TapHandler { id: rfTap5; onTapped: { secList.forceActiveFocus(); secList.sel = srow.index; } onDoubleTapped: if (srow.modelData.settings) win.settings(srow.modelData.settings) }
                                TapHandler { acceptedButtons: Qt.RightButton; onTapped: { secList.sel = srow.index; win.secMenu(srow.modelData); } }
                                RoseFace {
                                    plain: true; asRow: true; on: secList.sel === srow.index; pressed: rfTap5.pressed; hot: srHov.hovered; rowLit: secList.activeFocus ? 0.5 : 0.28
                                    anchors.fill: parent
                                    anchors.topMargin: 1
                                    anchors.bottomMargin: 1
                                    radius: 5
                                    color: secList.sel === srow.index ? FaceKit.instWashHot : (srHov.hovered ? FaceKit.instWash : "transparent")
                                    border.width: secList.sel === srow.index && secList.activeFocus ? 1 : 0
                                    border.color: win.iceFocus
                                }
                                GlyphIcon {
                                    id: srIcon
                                    x: Theme.s3
                                    y: Theme.s3
                                    size: 14
                                    name: srow.modelData.level === 0 ? "check" : (srow.modelData.level >= 1 ? "warn" : "info")
                                    color: srow.modelData.level === 0 ? Theme.swaOkMi : (srow.modelData.level >= 1 ? win.heat : FaceKit.instMuted)
                                }
                                ColumnLayout {
                                    id: srCol
                                    anchors.left: srIcon.right
                                    anchors.leftMargin: Theme.s3
                                    anchors.right: parent.right
                                    anchors.rightMargin: Theme.s4
                                    anchors.top: parent.top
                                    anchors.topMargin: Theme.s2
                                    spacing: 1
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: Theme.s3
                                        Text {
                                            renderType: Theme.textCrisp
                                            textFormat: Text.PlainText
                                            text: String(srow.modelData.label || "")
                                            color: Theme.swaTextValue
                                            font.family: Theme.fUi
                                            font.pixelSize: Theme.tLabel
                                            font.weight: srow.modelData.level >= 1 ? Theme.wStrong : Font.Normal
                                        }
                                        Item { Layout.fillWidth: true }
                                        Text {
                                            renderType: Theme.textCrisp
                                            text: String(srow.modelData.state || "")
                                            color: srow.modelData.level >= 1 ? win.heatGlow : (srow.modelData.level === 0 ? Theme.swaTextValue : FaceKit.instMuted)
                                            font.family: Theme.swaNum; font.features: Theme.swaTnum
                                            font.pixelSize: Theme.tCaption
                                        }
                                        Text {
                                            renderType: Theme.textCrisp
                                            visible: String(srow.modelData.settings || "").length > 0
                                            text: qsTr("Settings ›")
                                            color: srHov.hovered ? win.iceInteractive : FaceKit.instDim
                                            font.family: Theme.fUi
                                            font.pixelSize: Theme.tMicro
                                            TapHandler { onTapped: win.settings(srow.modelData.settings) }
                                        }
                                    }
                                    Text {
                                        renderType: Theme.textCrisp
                                        Layout.fillWidth: true
                                        text: String(srow.modelData.detail || "")
                                        color: FaceKit.instMuted
                                        font.family: Theme.fUi
                                        font.pixelSize: Theme.tCaption
                                        wrapMode: Text.Wrap
                                    }
                                }
                            }
                        }
                        ScrollRail { flick: secList; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom }
                    }
                    Panel {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredWidth: 2
                        kicker: qsTr("LISTENING")
                        trailing: win.secLoaded ? qsTr("%1 open").arg(win.netPorts.length) : "…"
                        pipKind: win.secLoaded ? (win.netPorts.length > 0 ? "amber" : "ice") : "off"
                        AppSeg {
                            small: true
                            options: [{ value: false, label: qsTr("Network · %1").arg(win.netPorts.length) }, { value: true, label: qsTr("This computer · %1").arg(win.localPorts.length) }]
                            value: win.portsLocal
                            onSelected: function (v) { win.portsLocal = v; }
                        }
                        Item {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            ListView {
                                id: portList
                                anchors.fill: parent
                                clip: true
                                boundsBehavior: Flickable.StopAtBounds
                                model: win.portsLocal ? win.localPorts : win.netPorts
                                delegate: StatLine {
                                    required property var modelData
                                    width: portList.width - Theme.s3
                                    label: String(modelData.proto).toUpperCase() + "  " + modelData.port
                                    value: String(modelData.addr)
                                }
                            }
                            ScrollRail { flick: portList; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom }
                            Text {
                                renderType: Theme.textCrisp
                                anchors.centerIn: parent
                                width: parent.width - Theme.s6
                                horizontalAlignment: Text.AlignHCenter
                                wrapMode: Text.WordWrap
                                visible: win.secLoaded && portList.count === 0
                                text: win.portsLocal ? qsTr("Nothing is listening on this computer only.") : qsTr("Nothing is open to the network.")
                                color: FaceKit.instMuted
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tCaption
                            }
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Theme.s3
                        IceBtn { text: qsTr("Copy list"); onTapped: { win.copyText((win.portsLocal ? win.localPorts : win.netPorts).map(function (p) { return String(p.proto).toUpperCase() + " " + p.addr + ":" + p.port; }).join("\n")); win.note = qsTr("Port list copied"); } }
                        IceBtn { text: qsTr("Firewall"); onTapped: win.settings("firewall") }
                            Item { Layout.fillWidth: true }
                        }
                    }
                }
            }
        }
    }

    // ── the detail sheet: a crash record, a day's errors, a held file ──────
    Item {
        id: sheet
        anchors.fill: parent
        z: 80
        visible: win.sheetOpen
        Rectangle { anchors.fill: parent; color: FaceKit.a(Theme.swaVoid, 0.62) }
        TapHandler { onTapped: win.sheetOpen = false }
        Item {
            anchors.centerIn: parent
            width: Math.min(parent.width - Theme.s8 * 2, 760)
            height: Math.min(parent.height - Theme.s8 * 2, 520)
            TapHandler { }                                   // taps inside do not close it
            SetEtch { bleed: Theme.mxBleed; mx: Theme.mx; anchors.fill: parent; cut: Theme.instChamfer; edge: FaceKit.instLine; fill: FaceKit.a(Theme.swaVoid, 0.96) }
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: Theme.s5
                spacing: Theme.s3
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s3
                    Text {
                        renderType: Theme.textCrisp
                        Layout.fillWidth: true
                        text: win.sheetTitle
                        color: Theme.swaTextValue
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tLabel
                        font.weight: Theme.wStrong
                        elide: Text.ElideRight
                    }
                    IceBtn { text: qsTr("Copy all"); onTapped: { win.copyText(win.sheetLines.join("\n")); win.note = qsTr("Copied"); } }
                    IceBtn { text: qsTr("Close"); primary: true; onTapped: win.sheetOpen = false }
                }
                Item {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Flickable {
                        id: sheetFlick
                        anchors.fill: parent
                        clip: true
                        contentWidth: width
                        contentHeight: sheetText.implicitHeight
                        boundsBehavior: Flickable.StopAtBounds
                        TextEdit {
                            renderType: Theme.textCrisp
                            id: sheetText
                            width: parent.width - Theme.s4
                            readOnly: true
                            selectByMouse: true
                            text: win.sheetLines.join("\n")
                            color: FaceKit.instMuted
                            font.family: Theme.swaNum; font.features: Theme.swaTnum
                            font.pixelSize: Theme.tMicro
                            wrapMode: TextEdit.WrapAnywhere
                            FieldMenu { target: sheetText }
                        }
                    }
                    ScrollRail { flick: sheetFlick; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom }
                }
            }
        }
    }

    AskSheet { id: ask; anchors.fill: parent; z: 90 }

    // ── page helpers ────────────────────────────────────────────────────────
    function num(v) { return Number(v || 0).toLocaleString(Qt.locale(), "f", 0); }
    function span(s) {
        s = Math.max(0, Math.round(Number(s) || 0));
        if (s < 90) return qsTr("%1 s").arg(s);
        if (s < 5400) return qsTr("%1 min").arg(Math.round(s / 60));
        return qsTr("%1 h %2 min").arg(Math.floor(s / 3600)).arg(Math.round((s % 3600) / 60));
    }
    function baseName(p) { return String(p || "").replace(/^.*\//, "") || String(p || ""); }
    function dirName(p) { return String(p || "").replace(/\/[^\/]*$/, ""); }
    function shortDir(p) {
        var d = win.dirName(p).replace(/^\/home\/[^\/]+/, "~");
        return d.length > 56 ? "…" + d.slice(d.length - 55) : d;
    }
    function openInFiles(dir) { if (dir) Quickshell.execDetached(["qs", "ipc", "call", "files", "at", String(dir)]); }

    // Updates
    property string updQuery: ""
    readonly property var updRows: {
        var a = win.upd.packages || [], q = win.updQuery.trim().toLowerCase();
        var out = q.length ? a.filter(function (p) { return String(p.name).toLowerCase().indexOf(q) >= 0 || String(p.source || "").toLowerCase().indexOf(q) >= 0; }) : a.slice();
        out.sort(function (x, y) { return (y.restart ? 1 : 0) - (x.restart ? 1 : 0) || String(x.name).localeCompare(String(y.name)); });
        return out;
    }
    function pkgLine(p) { return p.name + "  " + p.from + " -> " + p.to + (p.restart ? "  (needs a restart)" : ""); }
    function pkgMenu(p) {
        Menu.openAtPointer([
            { label: qsTr("Copy name"), icon: "clip", action: function () { win.copyText(p.name); } },
            { label: qsTr("Copy name and versions"), icon: "clip", action: function () { win.copyText(win.pkgLine(p)); } },
            { label: qsTr("Copy the whole list"), icon: "clip", action: function () { win.copyText(win.updRows.map(win.pkgLine).join("\n")); } },
            { separator: true },
            { label: qsTr("Install in Settings"), icon: "dl", action: function () { win.settings("updates"); } }
        ], null, p.name, 0, 0);
    }
    readonly property var histRows: win.hist.transactions || []
    function txSummary(t) {
        var parts = [];
        if ((t.upgraded || []).length) parts.push(qsTr("%1 updated").arg(t.upgraded.length));
        if ((t.installed || []).length) parts.push(qsTr("%1 added").arg(t.installed.length));
        if ((t.removed || []).length) parts.push(qsTr("%1 removed").arg(t.removed.length));
        if ((t.downgraded || []).length) parts.push(qsTr("%1 rolled back").arg(t.downgraded.length));
        return (t.ok === false ? qsTr("failed · ") : "") + (parts.join(" · ") || qsTr("no changes"));
    }
    function txNames(t) {
        var n = [].concat(t.upgraded || [], t.installed || [], t.removed || [], t.downgraded || []).map(function (p) { return p.name; });
        return n.slice(0, 8).join(", ") + (n.length > 8 ? qsTr(" and %1 more").arg(n.length - 8) : "");
    }
    function txText(t) {
        var out = [win.when(t.when) + " — " + win.txSummary(t)];
        var sec = function (mark, a) { for (var i = 0; i < (a || []).length; i++) out.push(mark + " " + a[i].name + (a[i].ver ? "   " + a[i].ver : "")); };
        sec("↑", t.upgraded); sec("+", t.installed); sec("−", t.removed); sec("↓", t.downgraded);
        return out.join("\n");
    }

    // Health
    property bool healthOnlyProblems: false
    function checkRank(c) { var l = String(c.level || c.status).toLowerCase(); return l === "fail" ? 0 : (l === "warn" ? 1 : 2); }
    readonly property var healthRows: {
        var a = win.checks.slice().sort(function (x, y) { return win.checkRank(x) - win.checkRank(y); });
        return win.healthOnlyProblems ? a.filter(function (c) { return win.checkRank(c) < 2; }) : a;
    }
    function checkText(c) {
        var t = [String(c.name || "") + " — " + String(c.level || c.status || "")];
        if (c.detail) t.push(String(c.detail));
        if (c.fix) t.push(qsTr("Fix: %1").arg(c.fix));
        if (c.if_ignored) t.push(qsTr("If you wait: %1").arg(c.if_ignored));
        return t.join("\n");
    }
    function checkMenu(c) {
        var rows = [{ label: qsTr("Copy this check"), icon: "clip", action: function () { win.copyText(win.checkText(c)); } }];
        if (c.fix)
            rows.push({ label: qsTr("Copy the fix"), icon: "clip", action: function () { win.copyText(String(c.fix)); } });
        rows.push({ separator: true });
        rows.push({ label: qsTr("Run the checks again"), icon: "refresh", action: function () { win.runHealth(false); } });
        rows.push({ label: qsTr("Open Health in Settings"), icon: "heart", action: function () { win.settings("health"); } });
        Menu.openAtPointer(rows, null, String(c.name || qsTr("Health")), 0, 0);
    }

    // Backup
    readonly property var bkRuns: {
        var a = ((win.bkStatus && win.bkStatus.runs) || []).slice();
        a.sort(function (x, y) { return String(x.when).localeCompare(String(y.when)); });
        return a;
    }

    // Overview queue
    function needMenu(n) {
        var rows = [{ label: qsTr("Open %1").arg(n.go), icon: "apps", action: function () { win.tab = n.go; } }];
        if (n.settings)
            rows.push({ label: qsTr("Open in Settings"), icon: "lock", action: function () { win.settings(n.settings); } });
        rows.push({ separator: true });
        rows.push({ label: qsTr("Copy"), icon: "clip", action: function () { win.copyText(n.tag + ": " + n.title + " — " + n.sub); } });
        Menu.openAtPointer(rows, null, n.tag, 0, 0);
    }

    // Protection
    property string vaultQuery: ""
    readonly property string defAge: {
        var d = Number(win.defs.days);
        if (isNaN(d)) return "—";
        return d <= 0 ? qsTr("from today") : (d === 1 ? qsTr("1 day old") : qsTr("%1 days old").arg(d));
    }
    readonly property var vaultRows: {
        var q = win.vaultQuery.trim().toLowerCase();
        var a = q.length ? win.vault.filter(function (v) { return (String(v.origin || "") + " " + String(v.signature || "")).toLowerCase().indexOf(q) >= 0; }) : win.vault.slice();
        a.sort(function (x, y) { return (Number(y.quarantined_at) || 0) - (Number(x.quarantined_at) || 0) || String(x.origin).localeCompare(String(y.origin)); });
        return a;
    }
    function vaultText(v) {
        return [win.baseName(v.origin) + " — " + String(v.signature || qsTr("unknown threat")),
                qsTr("Found in: %1").arg(win.dirName(v.origin)),
                qsTr("Held: %1 · %2").arg(win.when(v.quarantined_at)).arg(win.bytes(v.size)),
                "SHA-256: " + String(v.sha256 || "—")].join("\n");
    }
    function vaultDetails(v) {
        win.sheetTitle = qsTr("Held file · %1").arg(win.baseName(v.origin));
        win.sheetLines = [
            qsTr("Threat        %1").arg(String(v.signature || qsTr("unknown"))),
            qsTr("Was at        %1").arg(String(v.origin || "—")),
            qsTr("Size          %1 (%2 bytes)").arg(win.bytes(v.size)).arg(win.num(v.size)),
            qsTr("Held since    %1").arg(win.when(v.quarantined_at)),
            qsTr("Found by scan %1").arg(String(v.scan_id || "—")),
            qsTr("State         %1").arg(String(v.state || qsTr("held"))),
            qsTr("SHA-256       %1").arg(String(v.sha256 || "—")),
            qsTr("Vault id      %1").arg(String(v.id || "—")),
            "",
            String(v.note || ""),
            "",
            qsTr("Keep leaves it isolated in the vault. Restore puts it back exactly where it was. Delete removes it for good.")
        ];
        win.sheetOpen = true;
    }
    function vaultMenu(v) {
        Menu.openAtPointer([
            { label: qsTr("Details"), icon: "info", action: function () { win.vaultDetails(v); } },
            { label: qsTr("Show the folder in Files"), icon: "system-file-manager-symbolic", action: function () { win.openInFiles(win.dirName(v.origin)); } },
            { separator: true },
            { label: qsTr("Keep isolated"), icon: "shield", action: function () { win.vaultDo(v, "keep"); } },
            { label: qsTr("Restore…"), icon: "refresh", action: function () { win.vaultDo(v, "restore"); } },
            { label: qsTr("Delete…"), icon: "warn", action: function () { win.vaultDo(v, "delete"); } },
            { separator: true },
            { label: qsTr("Copy path"), icon: "clip", action: function () { win.copyText(String(v.origin || "")); } },
            { label: qsTr("Copy threat name"), icon: "clip", action: function () { win.copyText(String(v.signature || "")); } },
            { label: qsTr("Copy SHA-256"), icon: "clip", action: function () { win.copyText(String(v.sha256 || "")); } },
            { label: qsTr("Copy everything"), icon: "clip", action: function () { win.copyText(win.vaultText(v)); } }
        ], null, win.baseName(v.origin), 0, 0);
    }
    readonly property var protHistory: (win.prot.history || []).slice().sort(function (x, y) { return (Number(y.ts) || 0) - (Number(x.ts) || 0); })
    function protEventTitle(e) {
        var k = String(e.event || "");
        if (k === "quarantine") return qsTr("Held %1").arg(win.baseName(e.origin));
        if (k === "scan-complete") return qsTr("Scan finished") + (e.findings !== undefined ? qsTr(" · %1 found").arg(e.findings) : "");
        if (k === "restore") return qsTr("Restored %1").arg(win.baseName(e.origin));
        if (k === "delete") return qsTr("Deleted %1").arg(win.baseName(e.origin));
        if (k === "keep") return qsTr("Kept %1 isolated").arg(win.baseName(e.origin));
        return k.replace(/-/g, " ");
    }

    // Reliability
    property string relDay: ""
    readonly property var relRows: {
        var a = (win.rel.events || []).slice();
        if (win.relDay.length)
            a = a.filter(function (e) { return String(e.t).indexOf(win.relDay) === 0; });
        a.sort(function (x, y) { return String(y.t).localeCompare(String(x.t)); });
        return a;
    }
    readonly property int relCrashes: (win.rel.days || []).reduce(function (s, d) { return s + (Number(d.crashes) || 0); }, 0)
    readonly property var relSum: {
        var ds = (win.rel.days || []).filter(function (d) { return !win.relDay.length || d.day === win.relDay; });
        var s = { crashes: 0, kernel: 0, errors: 0, updates: 0 };
        for (var i = 0; i < ds.length; i++) {
            s.crashes += Number(ds[i].crashes) || 0; s.kernel += Number(ds[i].kernel) || 0;
            s.errors += Number(ds[i].errors) || 0; s.updates += (Number(ds[i].updates) || 0) > 0 ? 1 : 0;
        }
        return s;
    }
    function dayText(d) {
        return Qt.formatDate(new Date(d.day + "T12:00:00"), "ddd d MMM") + " · " + qsTr("%1 / 10").arg(d.score)
             + " · " + win.pl(d.crashes, qsTr("crash"), qsTr("crashes")) + " · " + win.pl(d.errors, qsTr("error"), qsTr("errors"))
             + (d.kernel > 0 ? " · " + win.pl(d.kernel, qsTr("kernel critical"), qsTr("kernel criticals")) : "")
             + (d.updates > 0 ? qsTr(" · updated") : "");
    }
    function evText(e) { return win.when(e.t) + " — " + String(e.title || "") + (e.detail ? "\n" + e.detail : ""); }
    function evOpen(e) {
        if (e.kind === "crash" && e.pid)
            return win.showCrash(e);
        if (e.kind === "update") {
            win.tab = "Updates";
            return;
        }
        win.showJournal(String(e.t).slice(0, 10));
    }
    function evMenu(e) {
        var rows = [];
        if (e.kind === "crash" && e.pid)
            rows.push({ label: qsTr("Crash details"), icon: "warn", action: function () { win.showCrash(e); } });
        if (e.kind === "update")
            rows.push({ label: qsTr("See what changed"), icon: "dl", action: function () { win.tab = "Updates"; } });
        rows.push({ label: qsTr("Error log for that day"), icon: "info", action: function () { win.showJournal(String(e.t).slice(0, 10)); } });
        rows.push({ label: qsTr("Show only that day"), icon: "log", action: function () { win.relDay = String(e.t).slice(0, 10); } });
        if (e.exe)
            rows.push({ label: qsTr("Copy program path"), icon: "clip", action: function () { win.copyText(String(e.exe)); } });
        rows.push({ separator: true });
        rows.push({ label: qsTr("Copy this event"), icon: "clip", action: function () { win.copyText(win.evText(e)); } });
        Menu.openAtPointer(rows, null, String(e.title || qsTr("Event")), 0, 0);
    }

    // Security
    property bool portsLocal: false
    readonly property var secRows: (win.sec.items || []).slice().sort(function (x, y) { return (y.level >= 1 ? 1 : 0) - (x.level >= 1 ? 1 : 0); })
    readonly property var netPorts: (win.sec.ports || []).filter(function (p) { return !p.local_only; })
    readonly property var localPorts: (win.sec.ports || []).filter(function (p) { return !!p.local_only; })
    function secText(i) { return String(i.label || "") + ": " + String(i.state || "") + (i.detail ? "\n" + i.detail : ""); }
    function secMenu(i) {
        var rows = [];
        if (i.settings)
            rows.push({ label: qsTr("Open in Settings"), icon: "lock", action: function () { win.settings(i.settings); } });
        rows.push({ label: qsTr("Copy"), icon: "clip", action: function () { win.copyText(win.secText(i)); } });
        Menu.openAtPointer(rows, null, String(i.label || qsTr("Security")), 0, 0);
    }
    Shortcut { sequences: ["Ctrl+F"]; enabled: win.visible && win.tab === "Protection"; onActivated: vaultField.focusField() }

    // `qs ipc call condition at <page>` — open on a page from a keybind, a notification or a test
    readonly property var ipcDoor: ipcH      // AppDoors.qml holds the target and calls in here (AppSlot.qml)
    IpcHandler {
        id: ipcH
        enabled: false
        target: "condition"
        function ready(): string { return "ready"; }
        function engage(): string { Bus.conditionOpen = true; return "open"; }
        function dismiss(): string { Bus.conditionOpen = false; return "closed"; }
        function at(page: string): string {
            for (var i = 0; i < win.tabs.length; i++)
                if (win.tabs[i].id.toLowerCase() === String(page).toLowerCase()) {
                    win.tab = win.tabs[i].id;
                    Bus.conditionOpen = true;
                    return win.tab;
                }
            return "unknown page";
        }
        function state(): string {
            return JSON.stringify({ open: win.visible, tab: win.tab, probing: win.probing, needs: win.needs.length,
                                    okBoards: win.okBoards, updates: win.updateCount, held: win.quarantineCount,
                                    checks: win.checks.length, events: (win.rel.events || []).length,
                                    security: (win.sec.items || []).length, ports: (win.sec.ports || []).length });
        }
    }
}
