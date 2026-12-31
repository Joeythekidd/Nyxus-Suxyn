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
import "files"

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
    function kick(p) { watchdog.restart(); p.running = false; p.running = true; }
    function copyText(t) { Run.copy(t); }
    // a copy that claims success on screen goes through Run.copy's callbacks, so "copied" is only said when wl-copy took it
    function copySay(t, said) {
        Run.copy(t, function () { win.note = said; }, function (why) { win.note = qsTr("Couldn't copy — %1").arg(why); });
    }
    // Why a check gave nothing, as a whole sentence. The helper passes on the LAST LINE a tool printed, which can be the
    // tail of a longer message ("and all … commands are unaffected."): such a piece is told in our own words.
    readonly property var toolName: ({ upd: qsTr("The update check"), hist: qsTr("The update record"), health: qsTr("The health tool"), bk: qsTr("The backup tool"),
                                       prot: qsTr("The scanner"), rel: qsTr("The system log"), sec: qsTr("The security check"), sus: qsTr("The search") })
    function plainWhy(raw, k) {
        var t = String(raw || "").trim(), who = win.toolName[k] || qsTr("The check"), m;
        if (t === "" || t === "no output") return qsTr("%1 gave no answer.").arg(who);
        // the last line bin/nyxus-app-guard.sh prints, which speaks only when the program is not on this computer
        if (/tooling commands are unaffected/.test(t)) return qsTr("%1 is not part of this installation.").arg(who);
        if ((m = t.match(/^(\S+) is not installed$/))) return qsTr("%1 is not installed.").arg(m[1]);
        if ((m = t.match(/^(\S+) did not answer/))) return qsTr("%1 did not answer in time.").arg(m[1]);
        if ((m = t.match(/^\[Errno \d+\] [^:]+: '(.+)'$/))) return qsTr("%1 could not be opened.").arg(m[1]);
        if (/^[a-z]/.test(t) && !/^(nyxus|checkupdates|journalctl|coredumpctl|snapper|systemctl|pacman|error)/.test(t)) return qsTr("%1 stopped with an error.").arg(who);
        return /[.!?…]$/.test(t) ? t : t + ".";
    }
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
        var y = new Date(now.getFullYear(), now.getMonth(), now.getDate() - 1);         // the day before, also after a day of 23 hours
        if (d.toDateString() === y.toDateString()) return qsTr("yesterday %1").arg(hm);
        return Qt.formatDate(d, "ddd d MMM") + " " + hm;
    }
    // the same at the start of a line, a row or a cell
    function whenCap(t) { return win.capital(win.when(t)); }
    function capital(t) { return t.charAt(0).toUpperCase() + t.slice(1); }
    // a weekday and a time: stays true while the window is left open, and serves a time still to come
    function clock(t) {
        var d = (typeof t === "number") ? new Date(t > 1e12 ? t : t * 1000) : new Date(String(t));
        return !t || isNaN(d.getTime()) ? "—" : Qt.formatDate(d, "ddd") + " " + Qt.formatTime(d, Prefs.timeFmt);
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
    // T-0246: three words per probe. <x> holds the LAST GOOD answer and nothing else; <x>Loaded means a good
    // answer has arrived at least once; <x>Failed means the latest run gave none, with <x>Error saying why.
    // A failed read never replaces good data and never turns a board green — it is shown as its own state.
    property var upd: ({})
    property bool updLoaded: false
    property bool updFailed: false
    property string updError: ""
    property var hist: ({ transactions: [] })
    property bool histLoaded: false
    property bool histFailed: false
    property string histError: ""
    property var health: ({ checks: [] })
    property bool healthLoaded: false
    property bool healthFailed: false
    property string healthError: ""
    property bool healthFullRun: false
    property var bk: ({})
    property bool bkLoaded: false
    property bool bkFailed: false
    property string bkError: ""
    property var prot: ({})
    property bool protLoaded: false
    property bool protFailed: false
    property string protError: ""
    property bool protMissing: false                 // the failed read said the scanner is not installed
    property var rel: ({ days: [], events: [], failed_units: [] })
    property bool relLoaded: false
    property bool relFailed: false
    property string relError: ""
    property var sec: ({ items: [], ports: [] })
    property bool secLoaded: false
    property bool secFailed: false
    property string secError: ""
    property var sus: ({ problems: [], quiet: [] })
    property bool susLoaded: false
    property bool susFailed: false
    property string susError: ""
    // for a page that goes on showing the last good answer after a run that gave none: it says from when that is
    function older(k) { return win[k + "Loaded"] && win[k + "Failed"] ? qsTr("not read again, this is from %1").arg(win.clock(win.landedAt[k])) : ""; }
    // a figure of one check: "…" before its first answer, "—" when it gave none
    function cell(k, v) { return win[k + "Loaded"] ? String(win.n(v)) : win[k + "Failed"] ? "—" : "…"; }
    function row(label, value, warn) { return { label: label, value: String(win.n(value)), warn: warn === true }; }
    // the last 14 days as the helpers write a day
    function lastDays() {
        var out = [], now = new Date();
        for (var i = 13; i >= 0; i--) out.push(Qt.formatDate(new Date(now.getFullYear(), now.getMonth(), now.getDate() - i), "yyyy-MM-dd"));
        return out;
    }
    property var landedAt: ({})                     // <x>: when its last GOOD answer arrived
    readonly property bool probing: updProc.running || healthProc.running || bkProc.running || protProc.running || relProc.running || secProc.running
    readonly property int failedProbes: (win.updFailed ? 1 : 0) + (win.healthFailed ? 1 : 0) + (win.bkFailed ? 1 : 0)
                                      + (win.protFailed ? 1 : 0) + (win.relFailed ? 1 : 0) + (win.secFailed ? 1 : 0)

    // derived — the same honest rules the v2 board had: never a hopeful zero
    readonly property int updateCount: win.updLoaded ? (win.upd.count || 0) : -1
    readonly property var checks: win.health.checks || []
    readonly property int healthOk: win.checks.filter(function (c) { var l = String(c.level || c.status).toLowerCase(); return l === "ok" || l === "pass"; }).length
    readonly property int healthWarn: win.checks.filter(function (c) { return String(c.level || c.status).toLowerCase() === "warn"; }).length
    readonly property int healthFail: win.checks.filter(function (c) { return String(c.level || c.status).toLowerCase() === "fail"; }).length
    readonly property var bkStatus: win.bk.status || null
    readonly property var lastRun: win.bkStatus ? (win.bkStatus.last_run || null) : null
    readonly property bool backupUnavailable: win.bkLoaded && !win.bkStatus
    // the helper now says WHICH it is: the tool is not on this machine, or the read of it failed
    readonly property bool backupToolMissing: win.backupUnavailable && win.bk.tool_missing === true
    readonly property bool backupHadRun: !!(win.lastRun && win.lastRun.when)
    readonly property bool backupLastOk: !!(win.lastRun && win.lastRun.ok)
    readonly property var snaps: win.bk.snapshots || []
    // T-0147 (the audit of Dec 23): a good run of ANY age kept the backup light green; here it was five days old while
    // the timer fires every night. A last good run this many days back is not "Backed up": the board says how old it
    // is, the light goes out and the queue names it.
    readonly property int backupStaleDays: 3
    function daysSince(t) {
        if (!t) return -1;
        var d = (typeof t === "number") ? new Date(t > 1e12 ? t : t * 1000) : new Date(String(t));
        return isNaN(d.getTime()) ? -1 : (Date.now() - d.getTime()) / 86400000;
    }
    readonly property real backupAge: win.backupHadRun ? win.daysSince(win.lastRun.when) : -1
    readonly property bool backupStale: win.backupHadRun && win.backupLastOk && win.backupAge >= win.backupStaleDays
    // T-0147: a firmware (BIOS) update the maker offers was shown only on Settings > Updates and counted nowhere.
    // fwupd is asked what it already knows (no download, no root, no password), when the window opens and on a
    // Check: never on a clock. When it cannot be asked the Updates page says so; it is never read as "none".
    property var fw: ({ "loaded": false, "ok": false, "missing": false, "list": [], "error": "" })
    readonly property int fwCount: win.fw.loaded && win.fw.ok ? win.fw.list.length : 0
    readonly property string fwLine: win.fwCount > 0 ? qsTr("%1: %2 → %3").arg(win.fw.list[0].name).arg(win.fw.list[0].from || "?").arg(win.fw.list[0].to) : ""
    readonly property bool snapsDark: win.bk.snapshots_error !== undefined        // the list was not read; its reason may be empty
    readonly property bool snapshotsUnavailable: win.bkLoaded && win.snaps.length === 0 && win.snapsDark
    readonly property var protStatus: win.prot.status || ({})
    readonly property var vault: (win.prot.vault || []).filter(function (v) { return v.state === "quarantined" || v.state === "kept" || !v.state; })
    readonly property int quarantineCount: {
        var v = win.protStatus.vault || {};
        return typeof v.awaiting_decision === "number" ? v.awaiting_decision : win.vault.filter(function (x) { return x.state !== "kept"; }).length;
    }
    readonly property var defs: win.prot.defs || win.protStatus.definitions || ({})
    // the scanner answers an empty record when it has never scanned: that is no scan, not a scan that found nothing
    readonly property var lastScan: win.protStatus.last_scan && win.protStatus.last_scan.finished ? win.protStatus.last_scan : null
    // "0 waiting" beside no upgrade at all is only believed when the package log was read and holds none (a new computer)
    readonly property bool updSure: !!win.upd.last_upgrade || (win.relLoaded && !win.relFailed && win.relBlind.indexOf("updates") < 0)
    readonly property string firewall: {
        var it = win.secItem("firewall");
        return it ? String(it.state) : "";
    }
    readonly property var today: (win.rel.days || []).length ? win.rel.days[win.rel.days.length - 1] : null
    // which of the reliability records could not be read (the helper names them); a day scored on a blind
    // record has score null, and that is shown as "—", never as a healthy 10
    readonly property var relBlind: win.rel.sources_failed ? Object.keys(win.rel.sources_failed) : []
    // where the log cannot even list the starts of this computer, "0 crashes, 0 errors" from it are counted on nothing
    readonly property bool logDark: win.relBlind.indexOf("boots") >= 0
    function relDark(k) { return win.relBlind.indexOf(k) >= 0 || (win.logDark && (k === "crashes" || k === "kernel" || k === "errors")); }
    readonly property string relBlindText: {
        var words = { crashes: qsTr("crashes"), kernel: qsTr("kernel faults"), errors: qsTr("errors"), units: qsTr("services"), updates: qsTr("updates") };
        return (win.logDark ? [qsTr("the system log")] : []).concat(Object.keys(words).filter(function (k) { return win.relBlind.indexOf(k) >= 0 && !(win.logDark && k !== "units" && k !== "updates"); }).map(function (k) { return words[k]; })).join(", ");
    }
    function scoreOf(d) { return d && !win.logDark && d.score !== null && d.score !== undefined ? Number(d.score) : -1; }
    readonly property int secOpen: (win.sec.items || []).filter(function (i) { return i.level >= 1; }).length
    // a protection nobody could read is not one that is off
    readonly property string dnsFault: win.sec.secure && win.sec.secure.dns_error ? String(win.sec.secure.dns_error) : ""
    function secDark(i) { return i.state === "unknown" || !i.state || (i.state === "error" && win.dnsFault === ""); }
    function secState(i) { return !i ? "—" : win.secDark(i) ? qsTr("not read") : i.state === "error" ? qsTr("not working") : String(i.state); }
    // the helper describes an unread protection as if it were off; what nobody read is told as that
    function secDetail(i) {
        var d = String(i.detail || "");
        if (win.secDark(i)) return /could not be read/.test(d) ? d : qsTr("Whether this is on could not be read.");
        return i.state === "error" ? qsTr("It reports a fault: %1. Turn it off and on again in Settings.").arg(win.dnsFault.replace(/[.\s]+$/, "")) : d;
    }
    readonly property int secUnread: (win.sec.items || []).filter(function (i) { return i.level >= 1 && win.secDark(i); }).length
    function secItem(k) {
        var a = win.sec.items || [];
        for (var i = 0; i < a.length; i++)
            if (a[i].key === k)
                return a[i];
        return null;
    }
    // "All quiet" is only said once every board has answered and none of the answers was a failure
    readonly property string subLine: win.probing || !win.checked ? qsTr("Checking…")
        : (win.failedProbes > 0 && win.needs.length === win.failedProbes ? win.pl(win.failedProbes, qsTr("check could not be run"), qsTr("checks could not be run"))
           : (win.needs.length ? win.pl(win.needs.length, qsTr("thing needs you"), qsTr("things need you")) : qsTr("All quiet")))

    // ── the queue. This is why the surface exists. ─────────────────────────
    readonly property var needs: {
        var out = [];
        // a check that could not be run comes first: it may be hiding anything below
        var could = [
            { bad: win.secFailed, name: qsTr("security"), go: "Security" },
            { bad: win.protFailed, name: qsTr("protection"), go: "Protection" },
            { bad: win.updFailed, name: qsTr("update"), go: "Updates" },
            { bad: win.healthFailed, name: qsTr("health"), go: "Health" },
            { bad: win.bkFailed, name: qsTr("backup"), go: "Backup" },
            { bad: win.relFailed, name: qsTr("reliability"), go: "Reliability" }
        ];
        for (var ci = 0; ci < could.length; ci++)
            if (could[ci].bad)
                out.push({ tag: qsTr("Not read"), icon: "warn", go: could[ci].go, settings: "",
                           title: qsTr("The %1 check could not be run").arg(could[ci].name),
                           sub: qsTr("The reason is on its board. The button “Check everything” tries it again.") });
        if (win.quarantineCount > 0)
            out.push({ tag: qsTr("Quarantine"), icon: "shield", go: "Protection", settings: "security",
                       title: win.quarantineCount === 1 ? qsTr("1 file held") : qsTr("%1 files held").arg(win.quarantineCount),
                       sub: qsTr("Held, not deleted — they wait for your decision") });
        if (win.updateCount > 0)
            out.push({ tag: qsTr("Updates"), icon: "dl", art: "nyxus-updates", go: "Updates", settings: "updates",
                       title: win.updateCount === 1 ? qsTr("1 update ready") : qsTr("%1 updates ready").arg(win.updateCount),
                       sub: (win.upd.restart_needed ? qsTr("Includes system parts that need a restart · ") : "") + qsTr("A snapshot is taken before anything is applied") });
        if (win.fwCount > 0)
            out.push({ tag: qsTr("Firmware"), icon: "chip", go: "Updates", settings: "updates",
                       title: win.fwCount === 1 ? qsTr("A firmware update is waiting") : qsTr("%1 firmware updates are waiting").arg(win.fwCount),
                       sub: win.fwLine + " · " + qsTr("Settings > Updates has it. Keep the charger in; the computer restarts to install it.") });
        if (win.upd.kernel_restart_pending)
            out.push({ tag: qsTr("Restart"), icon: "refresh", go: "Updates", settings: "",
                       title: qsTr("Restart to finish the last update"),
                       sub: qsTr("The kernel %1 is still running; the installed one replaces it at the next start").arg(win.upd.running_kernel || "") });
        if (win.diskPct >= 75)
            out.push({ tag: qsTr("Disk"), icon: "disk", mark: "drive-harddisk", go: "Health", settings: "storage",
                       title: qsTr("Root disk at %1%").arg(win.diskPct), sub: Sys.diskText });
        for (var hi = 0; hi < win.checks.length; hi++) {
            var hc = win.checks[hi], lv = String(hc.level || hc.status).toLowerCase();
            if (lv === "fail" || (lv === "warn" && (hc.service === true || hc.service === "True")))
                out.push({ tag: lv === "fail" ? qsTr("Failing") : qsTr("Service"), icon: "warn", go: "Health", settings: "health", key: hc.name,
                           title: win.checkName(hc), fix: hc.if_ignored ? String(hc.fix || "") : "", sub: (hc.if_ignored ? qsTr("If you wait: ") + hc.if_ignored : (hc.fix || hc.detail || "")) });
        }
        if (win.backupLoaded2 && win.backupHadRun && !win.backupLastOk)
            out.push({ tag: qsTr("Backup"), icon: "dl", art: "nyxus-backup", go: "Backup", settings: "backup", title: qsTr("The last backup failed"), sub: win.when(win.lastRun.when) });
        if (win.backupLoaded2 && win.backupStale)
            out.push({ tag: qsTr("Backup"), icon: "dl", art: "nyxus-backup", go: "Backup", settings: "backup",
                       title: qsTr("No backup for %1 days").arg(Math.floor(win.backupAge)),
                       sub: qsTr("The last good run was %1. Backup shows why the nightly run stopped, and can run one now.").arg(win.when(win.lastRun.when)) });
        if (win.today && win.today.crashes > 0)
            out.push({ tag: qsTr("Stability"), icon: "warn", go: "Reliability", settings: "",
                       title: win.today.crashes === 1 ? qsTr("1 program crashed today") : qsTr("%1 programs crashed today").arg(win.today.crashes),
                       sub: qsTr("Reliability shows which, and the details") });
        if (win.firewall === "off")
            out.push({ tag: qsTr("Firewall"), icon: "shield", mark: "security-low", go: "Security", settings: "firewall",
                       title: qsTr("Firewall is off"), sub: qsTr("Inbound is open. Security still has the switch.") });
        return out;
    }
    readonly property bool backupLoaded2: win.bkLoaded

    // ── the ring: how many of the six boards are green — a real count, never a score ──
    // T-0246: a board whose latest read FAILED is never green and never shows its stale reading as current:
    // it reads "not read" with the helper's reason, until a run answers again.
    readonly property var boards: [
        { key: "prot", head: qsTr("PROTECTION"), go: "Protection", settings: "security",
          ok: win.protLoaded && !win.protFailed && !win.prot.vault_error && win.quarantineCount === 0 && win.defs.present === true && !!win.lastScan,
          reading: protProc.running ? "…" : (win.protFailed ? (win.protMissing ? qsTr("Unavailable") : qsTr("Not read")) : (!win.protLoaded ? "…" : (win.quarantineCount > 0 ? qsTr("%1 held").arg(win.quarantineCount) : (win.defs.present ? (win.lastScan ? qsTr("Active") : qsTr("Never scanned")) : win.defs.present === false ? qsTr("No definitions") : qsTr("Not read"))))),
          detail: win.protFailed ? (win.protMissing ? qsTr("nyxus-hemera is not installed") : (win.protError || qsTr("The scanner could not be read"))) : (!win.protLoaded ? "" : (win.prot.vault_error ? qsTr("The held files could not be read") : (win.lastScan ? qsTr("Last scan %1").arg(win.when(win.lastScan.finished)) + (win.lastScan.result ? " · " + String(win.lastScan.result).replace(/-/g, " ") : "") : win.defs.present ? qsTr("Definitions %1").arg(win.defAge) : qsTr("Never scanned")))) },
        { key: "upd", head: qsTr("UPDATES"), go: "Updates", settings: "updates",
          ok: win.updLoaded && !win.updFailed && win.updateCount === 0 && win.updSure && !win.upd.kernel_restart_pending && win.fwCount === 0,
          reading: updProc.running ? "…" : (win.updFailed ? qsTr("Not read") : (!win.updLoaded ? "…" : (win.updateCount === 0 ? (win.fwCount > 0 ? qsTr("Firmware waiting") : win.updSure ? qsTr("Up to date") : qsTr("Not read")) : qsTr("%1 waiting").arg(win.updateCount)))),
          detail: win.updFailed ? (win.updError || qsTr("The update check could not be run")) : (!win.updLoaded ? qsTr("Checking the mirrors…") : (win.upd.kernel_restart_pending ? qsTr("Restart to finish the last update") : (win.fwCount > 0 ? win.fwLine : win.upd.last_upgrade ? qsTr("Last upgrade %1").arg(win.when(win.upd.last_upgrade)) : win.updSure ? qsTr("No upgrade on record yet") : qsTr("None was found waiting, but the package log could not be read")))) },
        { key: "bk", head: qsTr("BACKUP"), go: "Backup", settings: "backup",
          ok: win.bkLoaded && !win.bkFailed && !win.backupUnavailable && (win.backupHadRun ? win.backupLastOk && !win.backupStale : win.snaps.length > 0),
          reading: bkProc.running ? "…" : (win.bkFailed ? qsTr("Not read") : (!win.bkLoaded ? "…" : (win.backupHadRun ? (win.backupLastOk ? (win.backupStale ? qsTr("%1 days old").arg(Math.floor(win.backupAge)) : qsTr("Backed up")) : qsTr("Last run failed")) : (win.backupToolMissing ? qsTr("Unavailable") : (win.backupUnavailable ? qsTr("Not read") : qsTr("Never run")))))),
          detail: win.bkFailed ? (win.bkError || qsTr("The backup record could not be read")) : (win.backupHadRun ? (win.backupStale ? qsTr("Last good run %1 · none since").arg(win.when(win.lastRun.when)) : qsTr("%1 · %2").arg(win.whenCap(win.lastRun.when)).arg(win.bytes(win.lastRun.bytes))) : (win.backupToolMissing ? qsTr("No off-disk backup tool on this machine") : (win.backupUnavailable ? win.plainWhy(win.bk.error, "bk") : qsTr("No off-disk backup yet")))) },
        { key: "heal", head: qsTr("HEALTH"), go: "Health", settings: "health",
          ok: win.healthLoaded && !win.healthFailed && win.healthFail === 0 && win.healthWarn === 0,
          reading: healthProc.running ? "…" : (win.healthFailed ? qsTr("Not read") : (!win.healthLoaded ? "…" : (win.healthFail ? qsTr("%1 failing").arg(win.healthFail) : (win.healthWarn ? qsTr("%1 to look at").arg(win.healthWarn) : qsTr("All good"))))),
          detail: win.healthFailed ? (win.healthError || qsTr("The health checks could not be run")) : (win.healthLoaded ? qsTr("%1 of %2 checks fine").arg(win.healthOk).arg(win.checks.length) : "") },
        { key: "rel", head: qsTr("STABILITY"), go: "Reliability", settings: "",
          ok: win.relLoaded && !win.relFailed && win.relBlind.length === 0 && !!win.today && win.today.crashes === 0 && win.today.kernel === 0,
          reading: relProc.running ? "…" : (win.relFailed ? qsTr("Not read") : (!win.relLoaded ? "…" : (win.scoreOf(win.today) >= 0 ? qsTr("%1 / 10").arg(win.today.score) : win.logDark ? qsTr("Not read") : win.today ? qsTr("Not scored") : "—"))),
          detail: win.relFailed ? (win.relError || qsTr("The record could not be read")) : (win.relBlind.length ? qsTr("Not read: %1").arg(win.relBlindText) : (win.today ? qsTr("Today: %1 · %2").arg(win.pl(win.today.crashes, qsTr("crash"), qsTr("crashes"))).arg(win.pl(win.today.errors, qsTr("error"), qsTr("errors"))) : "")) },
        { key: "sec", head: qsTr("SECURITY"), go: "Security", settings: "security",
          ok: win.secLoaded && !win.secFailed && !win.portsDark && win.secOpen === 0,
          reading: secProc.running ? "…" : (win.secFailed ? qsTr("Not read") : (!win.secLoaded ? "…" : (win.secOpen === 0 ? qsTr("All on") : win.secOpen > win.secUnread ? qsTr("%1 to look at").arg(win.secOpen - win.secUnread) : qsTr("%1 not read").arg(win.secUnread)))),
          detail: win.secFailed ? (win.secError || qsTr("The security checks could not be run")) : (win.secLoaded ? qsTr("Firewall %1 · Secure Boot %2").arg(win.secState(win.secItem("firewall"))).arg(win.secState(win.secItem("secureboot"))) : "") }
    ]
    // Under its reading each board lists its own last days (scans, upgrades, backups) or its parts, the weightiest first,
    // and then what stands now. Only from a check that has answered: before that the names stand with "…", after a
    // failed run with "—" and the time of the last good answer, and the older figures are not shown.
    readonly property var boardMore: {
        var of = function (k, running, head, empty, rows, facts) {
            var line = function (r) { return { label: String(r[0]), value: String(win.n(r[1])), warn: r[2] === true }; };
            if (!running && win[k + "Loaded"] && !win[k + "Failed"])
                return { head: head, rows: rows.length ? rows.map(line) : [{ label: empty, value: "", warn: false }], facts: facts.map(line) };
            var blank = [{ label: head, value: running ? "…" : "—", warn: false }].concat(facts.map(function (r) { return { label: String(r[0]), value: running ? "…" : "—", warn: false }; }));
            if (!running && win[k + "Failed"] && win.landedAt[k]) blank.unshift({ label: qsTr("Last good answer"), value: win.clock(win.landedAt[k]), warn: false });
            return { head: "", rows: [], facts: blank };
        };
        var notRead = qsTr("not read"), sc = win.lastScan, d = win.defs, b = win.bkStatus, au = win.upd.autoupdate;
        var blind = win.relDark, relOn = win.relLoaded && !win.relFailed && !relProc.running;
        var ups = (win.rel.events || []).filter(function (e) { return e.kind === "update"; });
        var scans = win.protHistory.filter(function (e) { return /^scan-/.test(String(e.event)); });
        return {
            prot: of("prot", protProc.running, qsTr("Last scans"), win.prot.history_error ? qsTr("The scan record was not read") : qsTr("No scan on record"),
                scans.map(function (e) {
                    return e.event !== "scan-complete" ? [win.whenCap(e.ts), e.event === "scan-skipped" ? qsTr("skipped") : qsTr("failed"), true]
                         : [win.whenCap(e.ts), e.findings > 0 ? qsTr("%1 found").arg(e.findings) : win.pl(win.num(e.files), qsTr("file"), qsTr("files")), e.findings > 0]; }), [
                [qsTr("Definitions"), d.present ? win.defAge : d.present === false ? qsTr("none") : notRead, !d.present || (d.days || 0) > 7],
                [qsTr("Held for you"), win.prot.vault_error ? notRead : win.quarantineCount, win.quarantineCount > 0],
                [qsTr("Signature files"), d.present ? win.num(d.files) : "—"],
                [qsTr("Last scan took"), sc && sc.started ? win.span(sc.finished - sc.started) : "—"],
                [qsTr("Could not be checked"), sc && sc.unreadable !== undefined ? win.pl(win.num(sc.unreadable), qsTr("file"), qsTr("files")) : "—"]]),
            upd: of("upd", updProc.running, qsTr("Last upgrades"), relProc.running ? qsTr("Reading…") : !relOn || blind("updates") ? qsTr("The package log was not read") : qsTr("None in the last 14 days"),
                !relOn || blind("updates") ? [] : ups.map(function (e) {
                    return [win.whenCap(e.t), e.level >= 1 ? qsTr("failed") : win.pl(parseInt(e.title) || 0, qsTr("package"), qsTr("packages")), e.level >= 1]; }), [
                [qsTr("Automatic updates"), au === "enabled" ? qsTr("on") : (!au || au === "unknown" ? notRead : qsTr("off"))],
                [qsTr("Next automatic run"), au === "enabled" ? win.nextRun(win.upd.autoupdate_next) : "—"],
                [qsTr("Firmware"), !win.fw.loaded ? "…" : win.fw.missing ? qsTr("not checked") : !win.fw.ok ? notRead : win.fwCount > 0 ? qsTr("%1 waiting").arg(win.fwCount) : qsTr("none offered"), win.fwCount > 0],
                [qsTr("Kernel running"), win.upd.running_kernel],
                [qsTr("Checked"), win.clock(win.upd.checked)]]),
            bk: of("bk", bkProc.running, qsTr("Last backups"), win.backupToolMissing ? qsTr("No backup tool") : win.backupUnavailable ? qsTr("The record was not read") : qsTr("No backup on record"),
                win.bkRuns.slice().reverse().map(function (r) { return [win.whenCap(r.when), r.ok ? win.bytes(r.bytes) : qsTr("failed"), !r.ok]; }), [
                [qsTr("Destinations"), !b ? "—" : win.bkTargets.length === 0 ? qsTr("none set") : qsTr("%1 of %2 connected").arg(win.bkTargets.filter(function (t) { return t.reachable; }).length).arg(win.bkTargets.length)],
                [qsTr("Snapshots"), win.snapWords],
                [qsTr("Newest snapshot"), win.snapNewest !== "" ? win.whenCap(win.snapNewest) : "—"],
                [qsTr("Daily run"), win.bkTimer],
                [qsTr("Files copied"), win.backupHadRun ? win.num(win.lastRun.files) : "—"]]),
            heal: of("health", healthProc.running, qsTr("Checks"), qsTr("No check answered"),
                win.checksByRank.map(function (c) { var r = win.checkRank(c); return [win.checkName(c), r === 0 ? qsTr("failing") : r === 1 ? qsTr("to look at") : qsTr("fine"), r < 2]; }), [
                [qsTr("Failing"), win.healthFail, win.healthFail > 0],
                [qsTr("To look at"), win.healthWarn, win.healthWarn > 0],
                [qsTr("Fine"), win.healthOk],
                [qsTr("Kind of check"), win.health.full ? qsTr("full") : qsTr("quick")],
                [qsTr("Checked"), win.clock(win.health.generated)]]),
            rel: of("rel", relProc.running, qsTr("Stopped most often"), blind("crashes") ? qsTr("The crashes were not read") : qsTr("No program stopped in 14 days"),
                blind("crashes") ? [] : win.crashers.map(function (c) { return [c.name, win.pl(c.count, qsTr("time"), qsTr("times")), true]; }), [
                [qsTr("Crashes in 14 days"), blind("crashes") ? notRead : win.relCrashes, win.relCrashes > 0],
                [qsTr("Failed services"), blind("units") ? notRead : (win.rel.failed_units || []).length, (win.rel.failed_units || []).length > 0],
                [qsTr("Errors today"), blind("errors") ? notRead : win.today ? win.num(win.today.errors) : "—"],
                [qsTr("Days with updates"), blind("updates") ? notRead : (win.rel.days || []).filter(function (x) { return x.updates > 0; }).length],
                [qsTr("Starts in the log"), blind("boots") ? notRead : win.rel.boots_kept]]),
            // the firewall and Secure Boot stand in the board's own line
            sec: of("sec", secProc.running, qsTr("Protections"), qsTr("No protection answered"),
                win.secRows.filter(function (i) { return i.key !== "firewall" && i.key !== "secureboot"; }).map(function (i) { return [String(i.label || "").replace(/ \(.*\)$/, ""), win.secState(i), i.level >= 1]; }), [
                [qsTr("Open to the network"), win.portsDark ? notRead : win.pl(win.netPorts.length, qsTr("port"), qsTr("ports"))],
                [qsTr("This computer only"), win.portsDark ? notRead : win.pl(win.localPorts.length, qsTr("port"), qsTr("ports"))],
                [qsTr("Not read"), win.secUnread, win.secUnread > 0],
                [qsTr("On or fine"), (win.sec.items || []).filter(function (i) { return i.level === 0; }).length]])
        };
    }
    readonly property int okBoards: win.boards.filter(function (b) { return b.ok; }).length
    // true once EVERY board has answered, one way or the other — one probe landing never says "checked"
    readonly property bool checked: (win.updLoaded || win.updFailed) && (win.healthLoaded || win.healthFailed)
                                 && (win.bkLoaded || win.bkFailed) && (win.protLoaded || win.protFailed)
                                 && (win.relLoaded || win.relFailed) && (win.secLoaded || win.secFailed)

    // ── loading ───────────────────────────────────────────────────────────
    function refresh() {
        win.kick(updProc);
        win.kick(healthProc);
        win.kick(bkProc);
        win.kick(protProc);
        win.kick(relProc);
        win.kick(secProc);
        win.kick(fwProc);
        win.kick(diskProc);
        if (win.tab === "Updates" || win.histLoaded)
            win.kick(histProc);
    }
    function refreshPage() {
        if (win.tab === "Updates") { win.kick(updProc); win.kick(histProc); win.kick(fwProc); }
        else if (win.tab === "Health") win.kick(healthProc);
        else if (win.tab === "Backup") win.kick(bkProc);
        else if (win.tab === "Protection") win.kick(protProc);
        else if (win.tab === "Reliability") win.kick(relProc);
        else if (win.tab === "Security") win.kick(secProc);
        else if (win.tab === "Changes") win.kick(susProc);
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
        if (win.tab === "Changes")
            win.kick(susProc);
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
        property bool awaiting: false           // kicked, and no stream has landed since (the watchdog answers these by hand)
        onRunningChanged: if (running) pr.awaiting = true
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                // Weather's S04-25 lesson: kick() restarts the probe, and the SUPERSEDED run is killed while
                // the new one is already running. Its empty stream is not an answer — drop it, never land it
                // as a false failure over the run that is still coming.
                if (String(this.text).trim() === "" && pr.running)
                    return;
                pr.awaiting = false;
                var j = null;
                try { j = JSON.parse(String(this.text)); } catch (e) { j = { ok: false, error: qsTr("The check gave no answer.") }; }
                if (pr.sink) pr.sink(j);
            }
        }
    }
    // every probe lands here: a good answer replaces the data and <k>Loaded turns true for good;
    // a failed one keeps the last good data and raises <k>Failed with the helper's own reason
    function land(k, j) {
        var good = !!j && j.ok !== false;
        win[k + "Failed"] = !good;
        win[k + "Error"] = good ? "" : win.plainWhy(j && j.error, k);
        if (good) {
            win[k] = j;
            win[k + "Loaded"] = true;
            var at = Object.assign({}, win.landedAt);
            at[k] = Date.now();
            win.landedAt = at;
        }
        return good;
    }
    // if a helper never becomes a process (python3 missing, a broken install) its stream never finishes and
    // nothing lands: after this long every probe still unanswered is marked failed, so "Checking every
    // board…" always resolves. Longer than the slowest helper run (health full allows 180 s), so a probe
    // that is merely slow is not cut short.
    Timer {
        id: watchdog
        interval: 240000
        onTriggered: {
            var ps = [[updProc, "upd"], [histProc, "hist"], [healthProc, "health"], [bkProc, "bk"],
                      [protProc, "prot"], [relProc, "rel"], [secProc, "sec"], [susProc, "sus"]];
            for (var i = 0; i < ps.length; i++) {
                var k = ps[i][1];
                // kicked and still unanswered: whether the process hangs or never started at all, the
                // probe is answered by hand as failed, so the page stops saying "Checking…"
                if (ps[i][0].awaiting) {
                    ps[i][0].awaiting = false;
                    ps[i][0].running = false;
                    win[k + "Failed"] = true;
                    win[k + "Error"] = qsTr("The check gave no answer in time.");
                }
            }
        }
    }
    Probe { id: updProc; command: ["python3", win.io(), "updates"]; sink: function (j) { if (win.land("upd", j)) UpdateWatch.publish(j.count || 0); } }
    Probe { id: histProc; command: ["python3", win.io(), "history", "90"]; sink: function (j) { win.land("hist", j); } }
    Probe {
        id: healthProc
        command: ["python3", win.io(), "health"]
        sink: function (j) {
            var good = win.land("health", j);
            // "Health checked …" is only written when a check actually answered (T-0246)
            if (win.note.indexOf(qsTr("health")) >= 0)
                win.note = good ? qsTr("Health checked %1").arg(win.when(Date.now())) : qsTr("The health check could not be run.");
            // a Full check is one run: the next plain kick is the quick one again
            healthProc.command = ["python3", win.io(), "health"];
            win.healthFullRun = false;
        }
    }
    Probe { id: bkProc; command: ["python3", win.io(), "backup"]; sink: function (j) { win.land("bk", j); } }
    Probe { id: protProc; command: ["python3", win.io(), "protection"]; sink: function (j) { win.protMissing = j.ok === false && j.missing === true; win.land("prot", j); } }
    Probe { id: relProc; command: ["python3", win.io(), "reliability", "14"]; sink: function (j) { win.land("rel", j); } }
    Probe { id: secProc; command: ["python3", win.io(), "security"]; sink: function (j) { win.land("sec", j); } }
    Probe { id: susProc; command: ["python3", win.io(), "suspects"]; sink: function (j) { win.land("sus", j); } }
    // the firmware the maker offers, as fwupd already knows it. "2" is fwupd's own answer for "nothing to install".
    Process {
        id: fwProc
        running: false
        // RC is fwupdmgr's (or timeout's) own exit code, kept before anything else runs
        command: ["sh", "-c", 'command -v fwupdmgr >/dev/null 2>&1 || { echo "RC=127"; exit 0; }; '
                            + 'timeout 20 fwupdmgr get-updates --json --no-metadata-check 2>&1; rc=$?; echo; echo "RC=$rc"']
        stdout: StdioCollector { onStreamFinished: win.fw = win.fwRead(String(this.text)) }
    }
    // What fwupd answered, from its output and its exit code. "No update offered" is said ONLY when fwupd was asked
    // and said so: exit 0 with a list of devices and no release among them, or exit 2 (its own "nothing to do").
    // An error ({"Error": {...}} with --json, or plain words), no answer, or the time limit (124) is an error and is
    // told as one.
    function fwRead(text) {
        var at = text.lastIndexOf("RC="), rc = at >= 0 ? parseInt(text.substring(at + 3)) : -1;
        var body = at >= 0 ? text.substring(0, at).trim() : text.trim(), list = [], obj = null;
        try { obj = JSON.parse(body.substring(body.indexOf("{"))); } catch (e) { obj = null; }
        function bad(why) { return { "loaded": true, "ok": false, "missing": false, "list": [], "error": String(why).slice(0, 160) }; }
        if (rc === 127) return { "loaded": true, "ok": false, "missing": true, "list": [], "error": "" };
        if (rc === 124 || rc === 137) return bad(qsTr("fwupd did not answer in time"));
        if (rc === 2) return { "loaded": true, "ok": true, "missing": false, "list": [], "error": "" };
        var said = obj !== null && obj.Error ? String(obj.Error.Message || obj.Error.message || "") : "";
        if (rc !== 0 || obj === null || obj.Error || !(obj.Devices instanceof Array)) {
            var first = obj === null ? body.split("\n")[0] : "";
            return bad(said.length ? said : first.length ? first : (isNaN(rc) || rc <= 0) ? qsTr("fwupd gave no answer") : qsTr("fwupd stopped with error %1").arg(rc));
        }
        var devs = obj.Devices;
        for (var i = 0; i < devs.length; i++)
            if (devs[i].Releases && devs[i].Releases.length > 0)
                list.push({ "name": String(devs[i].Name || qsTr("Firmware")), "from": String(devs[i].Version || ""), "to": String(devs[i].Releases[0].Version || ""),
                            "maker": String(devs[i].Vendor || ""), "urgency": String(devs[i].Releases[0].Urgency || "") });
        return { "loaded": true, "ok": true, "missing": false, "list": list, "error": "" };
    }
    // How full this computer's own disk is, asked once each time the page is refreshed (read-only, three seconds at
    // most). The shell's shared figure is only kept fresh while Start or the vitals card is open, so it read 0 % here
    // until one of them had been.
    property int diskPct: -1                   // -1 = not read yet, or it could not be read
    Process {
        id: diskProc
        running: false
        command: ["timeout", "3", "df", "--output=pcent", "/"]
        stdout: StdioCollector {
            onStreamFinished: { var m = String(this.text).match(/(\d+)\s*%/); win.diskPct = m ? parseInt(m[1]) : -1; }
        }
    }
    Probe { id: crashProc; command: ["true"]; sink: function (j) { win.sheetLines = j.ok ? j.lines : [j.error || qsTr("No record of that crash.")]; } }
    Probe { id: journalProc; command: ["true"]; sink: function (j) { win.sheetLines = j.ok ? (j.lines.length ? j.lines : [qsTr("No error-level messages that day.")]) : [j.error || qsTr("The journal could not be read.")]; } }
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

    // ── Changes: what changed before it broke, and who changed which setting (W2-28, W2-25) ──────────────────
    // Both ways back are the ones Settings > Updates has, through the same job, so they outlive this window and Settings
    // shows how they came out: store-io `transaction downgrade` (pkexec nyxus-pkg-helper downgrade-files, signed files from
    // the package cache) and `transaction rollback --expect` (nyxus-undo, pinned to that one update).
    readonly property var undoJob: UpdateWatch.rollbackJob
    readonly property bool undoMine: win.undoJob.meta.by === "condition"
    // one row for each suspect, under the problem it belongs to
    readonly property var susRows: {
        var out = [];
        (win.sus.problems || []).forEach(function (p) {
            out.push({ head: true, p: p });
            p.suspects.forEach(function (s) { out.push({ head: false, p: p, s: s }); });
        });
        (win.sus.quiet || []).forEach(function (p) { out.push({ head: true, quiet: true, p: p }); });
        return out;
    }
    function susTitle(p) {
        return p.kind === "unit" ? qsTr("%1 failed").arg(p.name) : p.kind === "kernel" ? qsTr("The kernel reported a serious fault")
             : p.count === 1 ? qsTr("%1 stopped working").arg(p.name) : qsTr("%1 stopped working %2 times").arg(p.name).arg(p.count);
    }
    function undoStart(route, args, kernel, title) {
        win.undoJob.start(["timeout", "-k", "5", "3900", "python3", Quickshell.shellPath("store-io.py"), "transaction", route, "pacman"].concat(args),
                          { from: "updates", by: "condition", route: route, kernel: kernel, title: title });
    }
    readonly property string susCaution: qsTr("It changed shortly before the trouble began. That is a hint, not proof.")
    function askDown(s) {
        ask.show({ title: qsTr("Put the earlier %1 back?").arg(s.name), body: qsTr("Version %1 replaces %2, from the signed copy on this computer. The next update brings the newer one again.").arg(s.from).arg(s.to),
                   detail: s.files.length > 1 ? qsTr("Built together, so they go together: %1").arg(s.down.map(function (x) { return x.split("=")[0]; }).join(", ")) : "",
                   warn: win.susCaution, choices: [{ id: "go", label: qsTr("Put it back") }] },
                 function (c) { if (c === "go") win.undoStart("downgrade", s.files, false, qsTr("Putting the earlier %1 back").arg(s.name)); });
    }
    function askUndo(s) {
        ask.show({ title: qsTr("Undo the whole last update?"), body: qsTr("It changed %1. The system files it changed go back to how they were before it; a restore point is made first. Restart afterwards.").arg(win.pl(s.undoCount, qsTr("package"), qsTr("packages"))),
                   detail: qsTr("“See it first” opens Settings > Updates, which lists every package."),
                   warn: win.susCaution, choices: [{ id: "see", label: qsTr("See it first") }, { id: "go", label: qsTr("Undo the update"), danger: true }] },
                 function (c) {
                     if (c === "see") win.settings("updates");
                     else if (c === "go") win.undoStart("rollback", ["--expect=" + s.undo], s.kernel === true, qsTr("Undoing the update"));
                 });
    }
    readonly property string undoLine: {
        const j = win.undoJob;
        if (j.busy) return String(j.meta.title || qsTr("Undoing the update")) + "… " + j.lastLine;
        if (!win.undoMine || !j.seen || j.phase === "") return "";
        if (j.ok && j.result && j.result.ok) return j.meta.route === "downgrade" ? qsTr("The earlier version is back. Open programs use it after they restart.") : qsTr("The update was undone. Restart the computer to finish.");
        return qsTr("It was not done.") + " " + (j.phase === "refused" ? j.problem : j.result && j.result.error ? String(j.result.error)
             : j.code === 126 || j.code === 127 ? qsTr("The password prompt was cancelled or refused, so nothing was changed.") : qsTr("Settings > Updates shows where things stand."));
    }
    Connections {
        target: win.undoJob
        function onFinished() { if (win.tab === "Changes") win.kick(susProc); }
    }
    readonly property var setRows: SettingsStore.history.slice().reverse()
    function setName(key) { var t = String(key).replace(/_/g, " "); return t.charAt(0).toUpperCase() + t.slice(1); }
    function setValue(v) {
        if (v === undefined) return qsTr("standard");
        if (v === true) return qsTr("on");
        if (v === false) return qsTr("off");
        var t = typeof v === "string" ? (v === "" ? qsTr("empty") : v) : JSON.stringify(v);
        return t.length > 60 ? t.slice(0, 59) + "…" : t;
    }
    function setWho(e) {
        var by = String(e.by || "");
        if (by === "outside") return e.away ? qsTr("outside Settings, while the desktop was not running") : qsTr("outside Settings");
        if (by === "reset") return qsTr("by a full reset");
        if (by === "migration") return qsTr("by a Nyxus update");
        if (by === "undo") return qsTr("by Undo");
        if (by === "" || by === "Settings") return qsTr("in Settings");
        if (by.indexOf("SetPage") === 0) return qsTr("in Settings, %1").arg(by.slice(7));
        if (/^(FlyCard|SidePanel)$/.test(by)) return qsTr("in the side panel");
        return qsTr("by %1").arg(by);
    }
    function setText(e) {
        return win.when(e.t) + "  " + e.key + ": " + (e.hidden ? qsTr("changed (hidden)") : win.setValue(e.old) + " → " + win.setValue(e.new)) + "  " + win.setWho(e);
    }
    function setAct(e) {
        var pg = SettingsStore.pageFor(e.key);
        if (pg !== "") { win.settings(pg); return; }
        var why = SettingsStore.undoChange(e.id);
        win.note = why === "" ? qsTr("%1 is back to %2").arg(win.setName(e.key)).arg(win.setValue(e.old)) : why;
    }
    function setMenu(e) {
        var rows = [];
        if (SettingsStore.isCurrent(e))
            rows.push({ label: SettingsStore.pageFor(e.key) !== "" ? qsTr("Open its Settings page") : qsTr("Undo this change"), icon: "refresh", action: function () { win.setAct(e); } });
        rows.push({ label: qsTr("Copy this change"), icon: "clip", hint: "Ctrl+C", action: function () { win.copyText(win.setText(e)); } });
        Menu.openAtPointer(rows, null, win.setName(e.key), 0, 0);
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
    // ── T-0147: a program's own mark ───────────────────────────────────────────────────────────────────────────
    // The icon of the app a program belongs to (its desktop entry, by the program's file name); "" when it has none: a
    // service, a helper. The mark carries the app's OWN colour wherever the program is named (OwnKit.Mark reads it from
    // the icon). Asked once per name and kept: no file is read, nothing is polled.
    property var markSeen: ({})
    function appIconOf(exe) {
        var k = String(exe || "");
        k = k.substring(k.lastIndexOf("/") + 1);
        if (!k.length || k === "?") return "";
        if (win.markSeen[k] !== undefined) return win.markSeen[k];
        // the list of apps arrives a moment after the shell starts: until it has, "none" is not an answer to keep
        var ready = DesktopEntries.applications && DesktopEntries.applications.values.length > 0;
        var de = DesktopEntries.heuristicLookup(k);
        var ic = de && de.icon ? String(de.icon) : "";
        if (ready || ic !== "") win.markSeen[k] = ic;
        return ic;
    }
    // one figure of the stage: its name, the value in the colour of its state (plain, warm, wrong), its unit
    component Read: Column {
        id: rd
        property string label: ""
        property string value: ""
        property string unit: ""
        property int level: 0
        spacing: Theme.s1
        Accessible.role: Accessible.StaticText
        Accessible.name: rd.label + ": " + rd.value + (rd.unit !== "" ? " " + rd.unit : "")
        Text {
            renderType: Theme.textCrisp; textFormat: Text.PlainText
            text: rd.label
            color: FaceKit.instDim
            font.family: Theme.swaNum; font.features: Theme.swaTnum
            font.pixelSize: Theme.instTLabel; font.weight: Font.DemiBold; font.capitalization: Font.AllUppercase
            font.letterSpacing: 0.16 * Theme.instTLabel
        }
        Row {
            spacing: Theme.s2
            Text {
                id: rdVal
                renderType: Theme.textCrisp; textFormat: Text.PlainText
                text: rd.value
                color: rd.level === 2 ? Theme.swaDangerMi : rd.level === 1 ? Theme.swaWarnMi : Theme.swaW
                font.family: Theme.fUi; font.weight: Font.Light; font.features: Theme.swaTnum
                font.pixelSize: Theme.typePx(22)
            }
            Text {
                anchors.baseline: rdVal.baseline
                visible: rd.unit !== ""
                renderType: Theme.textCrisp; textFormat: Text.PlainText
                text: rd.unit
                color: FaceKit.instMuted
                font.family: Theme.fUi; font.pixelSize: Theme.tCaption
            }
        }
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
        property int pad: Theme.s5
        default property alias content: bodyCol.data
        Layout.fillWidth: true
        implicitHeight: 120
        clip: true
        readonly property bool hot: panelHov.hovered
        // the part of its height that is not its content
        readonly property real chrome: panel.pad + Theme.s3 + (panel.headed ? panelFrame.capH : panel.pad + (panel.kicker.length > 0 ? Theme.lhLabel : 0))
        HoverHandler { id: panelHov }
        // T-0215: under the black glass the card is the Control Board's frame on the window's one glass: its name and its
        // trailing word stand in the line, its state light before the name. The other looks keep the etched plate.
        readonly property bool framed: Theme.mxBleed
        readonly property bool headed: panel.framed && panel.kicker.length > 0
        BoardFrame {
            id: panelFrame
            anchors.fill: parent
            title: panel.kicker
            note: panel.trailing
            lit: panel.hot
            titleIndent: panel.kicker.length > 0 && panel.pipKind.length > 0 ? panelPip.width + Theme.s3 : 0
        }
        SetEtch { bleed: Theme.mxBleed; mx: Theme.mx
            visible: !panel.framed
            anchors.fill: parent
            cut: Theme.instChamfer
            edge: panel.hot ? FaceKit.instLine : FaceKit.instLineSoft
            fill: FaceKit.a(Theme.swaVoid, 0.34)
        }
        ColumnLayout {
            anchors.fill: parent
            anchors.margins: panel.pad
            anchors.topMargin: panel.headed ? 0 : panel.pad
            spacing: Theme.s3
            RowLayout {
                Layout.fillWidth: true
                Layout.preferredHeight: panel.headed ? panelFrame.capH : -1
                Layout.leftMargin: panel.headed ? panelFrame.lead - panel.pad : 0
                visible: panel.kicker.length > 0
                spacing: Theme.s3
                StatusPip { mx: Theme.mx
                    id: panelPip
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
                    textFormat: Text.PlainText
                    opacity: panel.framed ? 0 : 1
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
                    textFormat: Text.PlainText
                    opacity: panel.framed ? 0 : 1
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
            Layout.fillWidth: true
            Layout.minimumWidth: Math.min(implicitWidth, 48)
            textFormat: Text.PlainText
            text: statLine.label
            color: FaceKit.instDim
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption
            elide: Text.ElideRight
        }
        Text {
            renderType: Theme.textCrisp
            // as wide as its words and no wider, but it gives way in a narrow card
            Layout.fillWidth: true
            Layout.maximumWidth: Math.min(320, Math.ceil(implicitWidth))
            textFormat: Text.PlainText
            text: win.n(statLine.value)
            color: statLine.tone
            font.family: Theme.swaNum
            font.pixelSize: Theme.tCaption
            font.weight: statLine.strong ? Theme.wStrong : Font.Normal
            font.features: ({ "tnum": 1 })
            horizontalAlignment: Text.AlignRight
            elide: Text.ElideRight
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
        property string aside: ""               // a second text beside the name, where the row is wide enough for both
        property bool head: false
        property bool folded: false
        property bool selected: false
        property bool warn: false
        property int indent: 0
        property string art: ""                 // T-0147: the icon of the app this line is about ("" = the line mark)
        readonly property bool arted: ll.art !== "" && LookIcons.path(ll.art) !== ""
        property string mark: ""                // T-0171: the device ("drive-harddisk") or the state ("security-low") this line is about
        readonly property bool marked: llSign.drawn || llThing.drawn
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
                visible: ll.icon.length > 0 && !ll.arted && !ll.marked
                size: 14
                name: ll.icon.length ? ll.icon : "chip"
                color: ll.warn ? win.heat : (ll.head ? FaceKit.instAcc : FaceKit.instMuted)
            }
            Item {
                visible: ll.marked && !ll.arted
                Layout.preferredWidth: 20; Layout.preferredHeight: 20
                LookIcons.Sign { id: llSign; visible: llSign.drawn; anchors.centerIn: parent; name: ll.mark; box: 18; ink: FaceKit.instMuted }
                LookIcons.Art { id: llThing; visible: llThing.drawn; anchors.centerIn: parent; name: llSign.drawn ? "" : ll.mark; size: 20; bare: true }
            }
            Loader {
                active: ll.arted
                visible: active
                Layout.preferredWidth: 20; Layout.preferredHeight: 20
                sourceComponent: OwnKit.Mark { size: 20; icon: ll.art; glow: 0.24; reach: 2.2 }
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
                    font.family: Theme.fUi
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
                visible: ll.aside.length > 0 && ll.width >= 520
                Layout.preferredWidth: Math.round(ll.width * 0.42)
                textFormat: Text.PlainText
                text: ll.aside
                color: win.iceInteractive
                font.family: Theme.fUi
                font.pixelSize: Theme.tMicro
                wrapMode: Text.Wrap
                maximumLineCount: 2
                elide: Text.ElideRight
            }
            Text {
                renderType: Theme.textCrisp
                visible: ll.badge.length > 0
                textFormat: Text.PlainText
                text: ll.badge
                color: win.heatGlow
                font.family: Theme.fUi
                font.pixelSize: Theme.tMicro
                font.weight: Theme.wStrong
            }
            Text {
                renderType: Theme.textCrisp
                visible: ll.value.length > 0
                textFormat: Text.PlainText
                text: ll.value
                color: ll.warn ? win.heatGlow : FaceKit.instMuted
                font.family: Theme.swaNum
                font.pixelSize: Theme.tCaption
                font.features: ({ "tnum": 1 })
            }
        }
    }

    // one line of a board: a name (or a day) and its figure
    component BoardRow: Item {
        id: br
        property string label: ""
        property string value: ""
        property bool warn: false
        property bool head: false
        property bool rule: false               // a hairline above it: the list ends and what stands now begins
        Rectangle { visible: br.rule; width: parent.width; height: Theme.hair; color: FaceKit.instLineSoft }
        Text {
            id: brVal
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, Math.round(br.width * 0.6))
            renderType: Theme.textCrisp
            textFormat: Text.PlainText
            text: br.value
            color: br.warn ? win.heatGlow : Theme.swaTextValue
            font.family: Theme.swaNum; font.features: Theme.swaTnum
            font.pixelSize: Theme.tCaption
            elide: Text.ElideRight
        }
        AppCap { visible: br.head; width: parent.width; anchors.verticalCenter: parent.verticalCenter; label: br.label }
        Text {
            visible: !br.head
            anchors.left: parent.left
            anchors.right: brVal.left
            anchors.rightMargin: br.value.length ? Theme.s4 : 0
            anchors.verticalCenter: parent.verticalCenter
            renderType: Theme.textCrisp
            textFormat: Text.PlainText
            text: br.label
            color: FaceKit.instDim
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption
            elide: Text.ElideRight
        }
    }

    // What a board has under its reading: its last days or its parts, then what stands now; beside each other in a wide
    // board. As many whole lines as there is room for.
    component BoardBody: Item {
        id: bb
        property string key: ""
        // its lines are made again only when a word in them is another one, not with every answer of any check
        readonly property string moreText: JSON.stringify(win.boardMore[bb.key])
        readonly property var more: JSON.parse(bb.moreText)
        readonly property bool bars: bb.key === "rel" && win.relLoaded && !win.relFailed && !relProc.running && !win.logDark && (win.rel.days || []).some(function (d) { return win.scoreOf(d) >= 0; })
        readonly property bool two: bb.width >= 400 && (bb.bars || bb.more.rows.length > 0)
        readonly property int half: Math.floor((bb.width - Theme.s7) / 2)
        readonly property int barsH: !bb.bars ? 0 : bb.two || bb.height < 128 ? bb.height : Math.min(132, Math.round(bb.height * 0.5))
        clip: true
        readonly property var parts: {
            var out = bb.laid(), most = out.reduce(function (n, p) { return Math.max(n, p.lines.length); }, 1);
            out.forEach(function (p) { p.h = Math.min(24, (bb.height - p.y) / most); });
            return out;
        }
        function laid() {
            var m = bb.more, y0 = bb.bars && !bb.two ? bb.barsH + Theme.s3 : 0, n = Math.floor((bb.height - y0) / 18), out = [];
            if (n < 2) return out;
            var head = m.head.length ? [{ label: m.head, value: "", head: true }] : [], room = n - head.length;
            var put = function (x, y, w, lines) { if (lines.length) out.push({ x: x, y: y, w: w, lines: lines, h: 0 }); };
            if (bb.two) {
                if (bb.bars) put(bb.half + Theme.s7, 0, bb.half, head.concat(m.rows.slice(0, Math.max(1, room - m.facts.length)), m.facts.slice(0, room - 1)));
                else {
                    put(0, 0, bb.half, head.concat(m.rows.slice(0, room)));
                    put(bb.half + Theme.s7, 0, bb.half, [{ label: qsTr("Now"), value: "", head: true }].concat(m.facts.slice(0, room)));
                }
                return out;
            }
            var f = Math.min(m.facts.length, Math.max(room - m.rows.length, room >= 6 ? Math.floor(room * 0.45) : 0)), r = Math.min(m.rows.length, room - f);
            put(0, y0, bb.width, (r > 0 ? head.concat(m.rows.slice(0, r)) : []).concat(m.facts.slice(0, f).map(function (x, i) { return { label: x.label, value: x.value, warn: x.warn, rule: i === 0 && r > 0 }; })));
            return out;
        }
        DayBars {
            visible: bb.bars
            width: bb.two ? bb.half : bb.width
            height: bb.barsH
            onDayTapped: function (day) { win.relDay = day; win.tab = "Reliability"; }
        }
        Repeater {
            model: bb.parts
            Column {
                id: part
                required property var modelData
                x: part.modelData.x
                y: part.modelData.y
                Repeater {
                    model: part.modelData.lines
                    BoardRow {
                        required property var modelData
                        width: part.modelData.w
                        height: part.modelData.h
                        label: modelData.label
                        value: modelData.value
                        warn: modelData.warn === true
                        head: modelData.head === true
                        rule: modelData.rule === true
                    }
                }
            }
        }
    }

    // one thing that happened: a crash, an update, a start, a kernel fault
    component EventLine: ListLine {
        id: el
        property var ev: ({})
        icon: el.ev.kind === "crash" ? "warn" : (el.ev.kind === "update" ? "dl" : (el.ev.kind === "boot" ? "refresh" : "info"))
        art: el.ev.kind === "crash" ? win.appIconOf(el.ev.exe) : ""
        title: String(el.ev.title || "")
        sub: win.whenCap(el.ev.t) + (el.ev.detail ? "  ·  " + el.ev.detail : "")
        badge: el.ev.kind === "crash" ? qsTr("crash") : (el.ev.level >= 2 ? qsTr("critical") : "")
        warn: el.ev.level >= 2
    }

    // The last days, a bar for each. Of a day: h 0 to 1 (below 0: nothing to draw), hot, dim (quieter), mark (a point above it).
    component Bars: Item {
        id: bs
        property var cols: []                   // [{ day, h, hot, dim, mark, tip }]
        property string picked: ""
        property string note: ""                // said in the middle while there are no days
        signal dayTapped(string day)
        signal dayMenu(string day)
        readonly property int gap: bs.width < 360 ? 2 : 4
        readonly property real colW: Math.max(10, (bs.width - bs.gap * (bs.cols.length - 1)) / Math.max(1, bs.cols.length))
        Row {
            anchors.fill: parent
            spacing: bs.gap
            Repeater {
                model: bs.cols
                Item {
                    id: dayCol
                    required property var modelData
                    readonly property bool on: bs.picked !== "" && bs.picked === dayCol.modelData.day
                    readonly property real ink: dayCol.on || dayHov.hovered ? 0.95 : dayCol.modelData.dim ? 0.42 : 0.62
                    width: bs.colW
                    height: bs.height
                    HoverHandler { id: dayHov }
                    TapHandler { id: rfTap4; onTapped: bs.dayTapped(dayCol.modelData.day) }
                    TapHandler { acceptedButtons: Qt.RightButton; onTapped: bs.dayMenu(dayCol.modelData.day) }
                    SetTooltip { mx: Theme.mx; visible: dayHov.hovered; side: "above"; text: dayCol.modelData.tip; y: -height - 6; z: 100 }
                    RoseFace {
                        plain: true; asRow: true; on: dayCol.on; pressed: rfTap4.pressed; hot: dayHov.hovered; rowLit: 0.25
                        anchors.fill: parent
                        radius: 4
                        color: dayCol.on ? FaceKit.instWashHot : (dayHov.hovered ? FaceKit.instWash : "transparent")
                    }
                    Rectangle { property color swaInk: dayCol.modelData.hot ? win.heat : Theme.swaFill(win.iceInteractive, dayCol.ink); SwaPool {}
                        visible: dayCol.modelData.h >= 0
                        anchors.horizontalCenter: parent.horizontalCenter
                        anchors.bottom: dayLab.top
                        anchors.bottomMargin: 3
                        width: Math.max(Math.min(22, parent.width - 6), Math.min(48, Math.round(parent.width * 0.42)))
                        height: Math.max(3, (parent.height - 22) * Math.min(1, dayCol.modelData.h))
                        radius: 2
                        color: Theme.mxBleed ? "transparent" : dayCol.modelData.hot ? win.heat : Theme.soften(win.iceInteractive, dayCol.ink)
                    }
                    Rectangle {
                        visible: dayCol.modelData.mark === true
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
                        textFormat: Text.PlainText
                        text: Qt.formatDate(new Date(dayCol.modelData.day + "T12:00:00"), bs.colW >= 48 ? "ddd d" : "d")
                        color: dayCol.on ? Theme.swaTextValue : FaceKit.instDim
                        font.family: Theme.swaNum; font.features: Theme.swaTnum
                        font.pixelSize: Theme.tMicro
                    }
                }
            }
        }
        Text {
            renderType: Theme.textCrisp
            anchors.centerIn: parent
            width: parent.width
            visible: bs.cols.length === 0
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WordWrap
            textFormat: Text.PlainText
            text: bs.note
            color: FaceKit.instMuted
            font.family: Theme.fUi
            font.pixelSize: Theme.tCaption
        }
    }
    // how steady each day was (0 to 10): warm when something crashed, a point when it was updated; a day that could not be scored has no bar
    component DayBars: Bars {
        cols: (win.rel.days || []).map(function (d) {
            return { day: d.day, h: win.scoreOf(d) < 0 ? -1 : win.scoreOf(d) / 10, hot: d.crashes > 0 || d.kernel > 0, dim: d.errors > 0, mark: d.updates > 0, tip: win.dayText(d) };
        })
        picked: win.relDay
        note: win.relLoaded ? qsTr("No record") : win.relFailed ? qsTr("The record could not be read.") : qsTr("Reading the last two weeks…")
        onDayMenu: function (day) {
            var d = win.rel.days.filter(function (x) { return x.day === day; })[0];
            Menu.openAtPointer([
                { label: qsTr("Show only this day"), icon: "log", action: function () { win.tab = "Reliability"; win.relDay = day; } },
                { label: qsTr("Error log for this day"), icon: "info", action: function () { win.showJournal(day); } },
                { label: qsTr("Copy this day"), icon: "clip", action: function () { win.copyText(win.dayText(d)); } }
            ], null, day, 0, 0);
        }
    }

    // The reading at the head of a card, as large as on the Overview, and one line under it.
    component Reading: Column {
        id: rg
        property string text: ""
        property string line: ""
        property int lines: 2
        Layout.fillWidth: true
        spacing: Theme.s1
        Text {
            renderType: Theme.textCrisp
            width: rg.width
            textFormat: Text.PlainText
            text: rg.text
            color: FaceKit.text
            font.family: Theme.fUi; font.features: Theme.swaTnum
            font.pixelSize: Theme.instTRead
            font.weight: Theme.swaHeroW(Font.Bold)
            fontSizeMode: Text.HorizontalFit
            minimumPixelSize: Theme.instTTitle
            elide: Text.ElideRight
        }
        Text {
            renderType: Theme.textCrisp
            width: rg.width
            visible: rg.line.length > 0
            textFormat: Text.PlainText
            text: rg.line
            color: FaceKit.instDim
            font.family: Theme.fUi; font.features: Theme.swaTnum
            font.pixelSize: Theme.instTCap
            wrapMode: Text.WordWrap
            maximumLineCount: rg.lines
            elide: Text.ElideRight
        }
    }
    // A card's own lines: as many whole ones as there is room for. Every figure can be copied (right-click).
    component Rows: Item {
        id: rw
        property var lines: []                  // [{ label, value, warn, head, rule }]
        readonly property int fit: Math.min(rw.lines.length, Math.floor(rw.height / 18))
        readonly property real lineH: rw.fit > 0 ? Math.min(24, rw.height / rw.fit) : 0
        Layout.fillWidth: true
        Layout.fillHeight: true
        clip: true
        Repeater {
            model: rw.lines.slice(0, rw.fit)
            BoardRow {
                id: rwl
                required property var modelData
                required property int index
                y: rwl.index * rw.lineH
                width: rw.width
                height: rw.lineH
                label: rwl.modelData.label
                value: rwl.modelData.value
                warn: rwl.modelData.warn === true
                head: rwl.modelData.head === true
                rule: rwl.modelData.rule === true
                TapHandler { acceptedButtons: Qt.RightButton; onTapped: win.copyMenu(rwl.label, rwl.value) }
            }
        }
    }
    // the same lines where there can be more than fit
    component RowList: Item {
        id: rl
        property var lines: []
        property string note: ""
        Layout.fillWidth: true
        Layout.fillHeight: true
        ListView {
            id: rlView
            anchors.fill: parent
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            model: rl.lines
            delegate: BoardRow {
                id: rll
                required property var modelData
                width: rlView.width - (rlView.contentHeight > rlView.height ? Theme.s4 : 0)
                height: 22
                label: rll.modelData.label
                value: rll.modelData.value
                warn: rll.modelData.warn === true
                TapHandler { acceptedButtons: Qt.RightButton; onTapped: win.copyMenu(rll.label, rll.value) }
            }
        }
        ScrollRail { flick: rlView; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom }
        Empty { visible: rl.lines.length === 0; text: rl.note }
    }
    component Card: Panel { pad: Theme.s4; Layout.fillHeight: true; Layout.preferredWidth: 1 }
    // what a list says while it has nothing to list
    component Empty: Text {
        renderType: Theme.textCrisp
        anchors.centerIn: parent
        width: parent.width - Theme.s6
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.WordWrap
        textFormat: Text.PlainText
        color: FaceKit.instMuted
        font.family: Theme.fUi
        font.pixelSize: Theme.tCaption
    }
    function shareH(h, n, cols) { return Math.max(40, Math.min(56, Math.floor(h / Math.max(1, Math.ceil(n / cols))))); }
    // the height of a page's first line of cards, by the page's own height
    function cardH(h) { return h < 500 ? 112 : h < 660 ? 152 : h < 900 ? 172 : 196; }

    // A property row in a detail pane: label column, value that wraps, right-click copies.

    component PropLine: Item {
        id: pl
        property string label: ""
        property string value: ""
        property bool warn: false
        property int labelW: 150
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
            width: Math.min(pl.labelW, parent.width * 0.36)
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
            textFormat: Text.PlainText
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
                font.family: Theme.fUi; font.features: Theme.swaTnum
                font.pixelSize: Theme.tCaption
                wrapMode: Text.WordWrap
                maximumLineCount: 2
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
        { id: "Changes", label: qsTr("Changes"), icon: "clock" },
        { id: "Security", label: qsTr("Security"), icon: "lock" }
    ]
    function tabCount(id) {
        if (id === "Updates") return win.updateCount > 0 ? String(win.updateCount) : (win.upd.kernel_restart_pending || win.fwCount > 0 ? "!" : "");
        if (id === "Health") return win.healthFail + win.healthWarn > 0 ? String(win.healthFail + win.healthWarn) : "";
        if (id === "Protection") return win.quarantineCount > 0 ? String(win.quarantineCount) : "";
        if (id === "Reliability") return win.today && win.today.crashes > 0 ? String(win.today.crashes) : "";
        if (id === "Security") return win.secOpen > 0 ? String(win.secOpen) : "";
        if (id === "Backup") return win.bkLoaded && win.backupHadRun && (!win.backupLastOk || win.backupStale) ? "!" : "";
        return "";
    }
    function stepTab(d) {
        var i = 0;
        for (var k = 0; k < win.tabs.length; k++)
            if (win.tabs[k].id === win.tab)
                i = k;
        win.tab = win.tabs[(i + d + win.tabs.length) % win.tabs.length].id;
    }
    signal keysToPage(string page)
    function focusPage() {
        win.keysToPage(win.tab);                    // each page's own list takes them
        if (win.tab === "Overview") (ov.needN > 0 ? needList : ov).forceActiveFocus();
    }
    // Esc peels one layer at a time: a sheet, then a filter, then the window.
    Shortcut {
        sequences: ["Escape"]
        enabled: win.visible && !ask.shown
        onActivated: {
            if (win.sheetOpen) { win.sheetOpen = false; return; }
            if (win.updQuery.length || win.healthOnlyProblems || win.relDay.length) { win.updQuery = ""; win.healthOnlyProblems = false; win.relDay = ""; return; }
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
        // "Summary copied" is only said when wl-copy took it (Run.copy hears how the command ended)
        win.copySay(t.join("\n"), qsTr("Summary copied"));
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
                        font.family: Theme.fUi
                        font.pixelSize: Theme.instTLabel
                        font.weight: Font.DemiBold
                        font.letterSpacing: 0.16 * Theme.instTLabel
                    }
                    Item { Layout.fillWidth: true }
                    SetPill {
                        text: win.probing || !win.checked ? qsTr("checking")
                              : (win.failedProbes > 0 ? qsTr("not read") : (win.needs.length ? qsTr("needs you") : qsTr("quiet")))
                        level: win.probing || !win.checked ? 1 : (win.needs.length || win.failedProbes ? 1 : 0)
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

            // ── OVERVIEW: the ring with the first thing, the other things, six boards ────────────
            Item {
                id: ov
                anchors.fill: parent
                visible: win.tab === "Overview"
                activeFocusOnTab: true
                Keys.onPressed: function (ev) { win.needKey(ev); }
                readonly property int gap: Theme.s4
                // a big window puts the queue and what happened lately at the side; a small one is one column
                readonly property bool wide: ov.width >= 900 && ov.height >= 600
                readonly property int cols: ov.wide || ov.height >= 900 ? 2 : 3
                readonly property int rows: 6 / ov.cols
                readonly property int stageH: ov.height < 560 ? 128 : (ov.height < 860 ? 148 : 188)
                readonly property int bodyY: ov.stageH + ov.gap
                readonly property int sideW: ov.wide ? Math.round(ov.width * 0.36) : 0
                // the stage says the first thing, the queue the others: whole rows of it, never a cut one
                readonly property var rest: win.needs.slice(1)
                readonly property int needChrome: Theme.mxBleed ? 34 : 50
                readonly property int needRoom: ov.height - ov.bodyY - ov.gap - (ov.wide ? 200 : ov.rows * (ov.height < 560 ? 96 : 150) + (ov.rows - 1) * ov.gap)
                readonly property int needN: Math.min(ov.rest.length, Math.max(1, Math.floor((ov.needRoom - ov.needChrome) / 40)))
                readonly property int needH: ov.needN === 0 ? 0 : ov.needChrome + 40 * ov.needN
                readonly property int underNeed: ov.bodyY + (ov.needH > 0 ? ov.needH + ov.gap : 0)
                readonly property int boardsX: ov.wide ? ov.sideW + ov.gap : 0
                readonly property int boardsY: ov.wide ? ov.bodyY : ov.underNeed
                // beside the boards in a wide window; under them in a tall one, when they are high enough already
                readonly property int spare: ov.height - ov.boardsY - ov.rows * 236 - ov.rows * ov.gap
                readonly property int lateH: ov.wide ? ov.height - ov.underNeed : (ov.cols === 2 && ov.spare >= 150 ? ov.spare : 0)
                readonly property int boardsH: ov.height - ov.boardsY - (!ov.wide && ov.lateH > 0 ? ov.lateH + ov.gap : 0)
                Item {
                    id: stage
                    width: ov.width
                    height: ov.stageH
                    readonly property var first: win.needs.length > 0 ? win.needs[0] : null
                    readonly property string word: win.probing && !win.checked ? qsTr("Checking") : (!win.checked ? qsTr("Not checked") : (win.okBoards === win.boards.length && !stage.first ? qsTr("Healthy") : qsTr("Needs you")))
                    Accessible.role: Accessible.Grouping
                    Accessible.name: qsTr("Overall") + ": " + stage.word
                    HoverHandler { id: stageHov }
                    TapHandler { acceptedButtons: Qt.RightButton; onTapped: if (stage.first) win.needMenu(stage.first) }
                    OwnKit.Plate { anchors.fill: parent; radius: Theme.r3; lit: stageHov.hovered }
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Theme.s5; anchors.rightMargin: Theme.s6
                        spacing: Theme.s6
                        ConditionRing {
                            id: condRing
                            Layout.preferredWidth: stage.height - 2 * Theme.s3; Layout.preferredHeight: stage.height - 2 * Theme.s3
                            Layout.alignment: Qt.AlignVCenter
                            deep: true
                            boards: win.boards
                            checked: win.checked && !win.probing
                            onOpened: function (i) { win.tab = win.boards[i].go; }
                        }
                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.minimumWidth: 180
                            Layout.alignment: Qt.AlignVCenter
                            spacing: Theme.s2
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: Theme.s3
                                MbDot { Layout.alignment: Qt.AlignVCenter; hollow: !win.checked; tone: stage.first ? "hot" : "live" }
                                Text {
                                    renderType: Theme.textCrisp; textFormat: Text.PlainText
                                    text: !win.checked ? stage.word : stage.first ? qsTr("First: %1").arg(stage.first.tag) : stage.word
                                    color: FaceKit.instDim
                                    font.family: Theme.swaNum; font.features: Theme.swaTnum
                                    font.pixelSize: Theme.instTLabel; font.weight: Font.DemiBold; font.capitalization: Font.AllUppercase
                                    font.letterSpacing: 0.16 * Theme.instTLabel
                                }
                                Item { Layout.fillWidth: true }
                                Text {
                                    renderType: Theme.textCrisp; textFormat: Text.PlainText
                                    visible: win.needs.length > 1 && stage.width >= 560
                                    text: qsTr("and %1 more below").arg(win.needs.length - 1)
                                    color: FaceKit.instMuted
                                    font.family: Theme.fUi; font.pixelSize: Theme.tMicro
                                }
                            }
                            Text {
                                Layout.fillWidth: true
                                renderType: Theme.textCrisp; textFormat: Text.PlainText
                                text: !win.checked ? qsTr("Checking every board…") : stage.first ? stage.first.title : qsTr("All quiet")
                                color: Theme.swaW
                                font.family: Theme.fUi; font.weight: Font.Light; font.pixelSize: Theme.typePx(stage.width >= 860 ? 23 : 20)
                                elide: Text.ElideRight
                            }
                            Text {
                                Layout.fillWidth: true
                                renderType: Theme.textCrisp; textFormat: Text.PlainText
                                visible: text !== ""
                                text: !win.checked ? "" : stage.first ? stage.first.sub : qsTr("Nothing needs you. Every board below is quiet.")
                                color: Theme.swaT2
                                font.family: Theme.fUi; font.pixelSize: Theme.tCaption + 1
                                wrapMode: Text.WordWrap; maximumLineCount: 2; elide: Text.ElideRight
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                Layout.topMargin: Theme.s2
                                spacing: Theme.s5
                                IceBtn { visible: stage.first !== null; primary: true; text: stage.first ? qsTr("Open %1").arg(stage.first.go) : ""; onTapped: if (stage.first) win.tab = stage.first.go }
                                IceBtn { visible: stage.first !== null && !!stage.first.settings; text: qsTr("Open in Settings"); onTapped: if (stage.first) win.settings(stage.first.settings) }
                                Item { Layout.fillWidth: true }
                            }
                        }
                        // the four figures the summary always had (in a narrow window they step aside: the boards below say the same)
                        Rectangle { visible: reads.visible; Layout.preferredWidth: Theme.hair; Layout.preferredHeight: 100; Layout.alignment: Qt.AlignVCenter; color: FaceKit.instLineSoft }
                        GridLayout {
                            id: reads
                            visible: stage.width >= 660
                            Layout.alignment: Qt.AlignVCenter
                            columns: stage.width >= 1200 ? 4 : 2
                            columnSpacing: stage.width >= 1200 ? Theme.s10 : Theme.s6
                            rowSpacing: Theme.s4
                            Read { Layout.minimumWidth: 76; label: qsTr("Updates"); value: win.updFailed ? "—" : win.updLoaded && (win.updateCount > 0 || win.updSure) ? String(win.updateCount) : "—"; unit: win.updFailed || (win.updateCount === 0 && !win.updSure) ? qsTr("not read") : ""; level: !win.updFailed && win.updateCount > 0 ? 1 : 0 }
                            // "0 to look at" is only said once the checks have ANSWERED; before that, and on a failed run, it is an unread figure
                            Read { Layout.minimumWidth: 76; label: qsTr("Checks"); value: win.healthFailed ? "—" : (win.healthLoaded ? String(win.healthFail + win.healthWarn) : "—"); unit: win.healthFailed ? qsTr("not read") : (win.healthLoaded ? qsTr("to look at") : ""); level: win.healthFailed ? 0 : win.healthFail > 0 ? 2 : (win.healthWarn > 0 ? 1 : 0) }
                            Read { label: qsTr("Storage"); value: win.diskPct < 0 ? "\u2013" : String(win.diskPct); unit: win.diskPct < 0 ? "" : "%"; level: win.diskPct >= 90 ? 2 : (win.diskPct >= 75 ? 1 : 0)
                                   Accessible.description: win.diskPct < 0 ? qsTr("Not read yet") : "" }
                            Read { readonly property real score: win.relFailed ? -1 : win.scoreOf(win.today)
                                   label: qsTr("Stability"); value: score >= 0 ? String(score) : "—"; unit: score >= 0 ? "/10" : (win.relFailed || win.relBlind.length ? qsTr("not read") : ""); level: score < 0 ? 0 : score < 5 ? 2 : (score < 8 ? 1 : 0) }
                        }
                    }
                }
                Panel {
                    visible: ov.needN > 0
                    y: ov.bodyY
                    width: ov.wide ? ov.sideW : ov.width
                    height: ov.needH
                    kicker: qsTr("ALSO NEEDS YOU")
                    trailing: qsTr("Enter opens · right-click for more")
                    pipKind: "amber"
                    Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        ListView {
                            id: needList
                            anchors.fill: parent
                            clip: true
                            activeFocusOnTab: true
                            keyNavigationEnabled: false
                            boundsBehavior: Flickable.StopAtBounds
                            model: ov.rest
                            property int sel: -1
                            delegate: ListLine {
                                required property var modelData
                                required property int index
                                width: needList.width - Theme.s3
                                icon: modelData.icon
                                art: modelData.art || ""
                                mark: modelData.mark || ""
                                title: modelData.title
                                sub: modelData.sub
                                aside: modelData.fix || ""
                                value: modelData.tag
                                warn: true
                                selected: needList.activeFocus && needList.sel === index
                                onClicked: function (m) { needList.sel = index; win.tab = modelData.go; }
                                onMenu: { needList.sel = index; win.needMenu(modelData); }
                            }
                        }
                        ScrollRail { flick: needList; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom }
                    }
                }
                Panel {
                    visible: ov.lateH > 0
                    y: ov.height - ov.lateH
                    width: ov.wide ? ov.sideW : ov.width
                    height: ov.lateH
                    kicker: qsTr("LATELY")
                    trailing: win.relFailed ? qsTr("not read") : win.relBlind.length ? qsTr("not read: %1").arg(win.relBlindText) : win.relLoaded ? qsTr("14 days") : "…"
                    pipKind: win.relFailed || win.relBlind.length ? "amber" : win.relLoaded ? "ice" : "off"
                    Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        ListView {
                            id: lateList
                            anchors.fill: parent
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            model: win.relFailed ? [] : (win.rel.events || []).slice(0, 60)
                            delegate: EventLine {
                                required property var modelData
                                width: lateList.width - Theme.s3
                                ev: modelData
                                onClicked: function (m) { win.evOpen(modelData); }
                                onMenu: win.evMenu(modelData)
                            }
                        }
                        ScrollRail { flick: lateList; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom }
                        Text {
                            renderType: Theme.textCrisp
                            anchors.centerIn: parent
                            width: parent.width - Theme.s8
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.WordWrap
                            visible: lateList.count === 0
                            textFormat: Text.PlainText
                            text: win.relFailed ? win.relError : !win.relLoaded ? qsTr("Reading the last two weeks…")
                                  : win.relBlind.length ? qsTr("Nothing to show. Not read: %1.").arg(win.relBlindText) : qsTr("Nothing recorded in the last 14 days.")
                            color: FaceKit.instMuted
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tCaption
                        }
                    }
                }
                Item {
                    x: ov.boardsX
                    y: ov.boardsY
                    width: ov.width - ov.boardsX
                    height: ov.boardsH
                    Repeater {
                        model: 6                    // T-0304: by number: the list is new with every answer, and all six boards were made again each time
                        Item {
                            id: board
                            required property int index
                            readonly property var modelData: win.boards[board.index]
                            width: Math.floor((ov.width - ov.boardsX - (ov.cols - 1) * ov.gap) / ov.cols)
                            height: Math.floor((ov.boardsH - (ov.rows - 1) * ov.gap) / ov.rows)
                            x: (board.index % ov.cols) * (board.width + ov.gap)
                            y: Math.floor(board.index / ov.cols) * (board.height + ov.gap)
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
                            // T-0215: under the black glass the board is the Control Board's frame: its name in the line and
                            // its state pill at the line's far end. The other looks keep the etched tile.
                            // T-0218: in a board too narrow for both (the smallest window) the name keeps the line, whole,
                            // and the pill stands beside the reading instead.
                            readonly property bool pillShown: win.checked && board.modelData.reading !== "…"
                            readonly property bool pillInLine: !Theme.mxBleed || boardFrame.fits(boardPill.implicitWidth)
                            SetEtch { bleed: Theme.mxBleed; mx: Theme.mx
                                visible: !Theme.mxBleed
                                anchors.fill: parent
                                cut: Theme.instChamferTile
                                edge: bHov.hovered ? FaceKit.instLine : FaceKit.instLineSoft
                                fill: bHov.hovered ? FaceKit.instWashHot : FaceKit.instWash
                            }
                            BoardFrame {
                                id: boardFrame
                                anchors.fill: parent
                                title: board.modelData.head
                                lit: bHov.hovered
                                capH: 20
                                gapRight: boardPill.visible ? boardPill.width : 0
                            }
                            ColumnLayout {
                                anchors.fill: parent
                                anchors.margins: Theme.s4
                                anchors.topMargin: Theme.mxBleed ? 0 : Theme.s4
                                anchors.rightMargin: Theme.s4
                                spacing: Theme.s2
                                RowLayout {
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: Theme.mxBleed ? boardFrame.capH : -1
                                    Layout.rightMargin: Theme.mxBleed ? boardFrame.lead - Theme.s4 : 0
                                    Text {
                                        opacity: Theme.mxBleed ? 0 : 1          // the frame prints the name; this one only keeps the place, unseen
                                        renderType: Theme.textCrisp
                                        textFormat: Text.PlainText
                                        text: board.modelData.head
                                        color: FaceKit.instDim
                                        font.family: Theme.swaNum; font.features: Theme.swaTnum
                                        font.pixelSize: Theme.instTLabel
                                        font.weight: Font.DemiBold
                                        font.letterSpacing: 0.16 * Theme.instTLabel
                                    }
                                    Item { Layout.fillWidth: true }
                                    SetPill { id: boardPill; visible: board.pillShown && board.pillInLine; text: board.modelData.ok ? qsTr("OK") : qsTr("Look"); level: board.modelData.ok ? 0 : 1 }
                                }
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: Theme.s3
                                    Text {
                                        renderType: Theme.textCrisp
                                        Layout.fillWidth: true
                                        textFormat: Text.PlainText
                                        text: board.modelData.reading
                                        color: FaceKit.text
                                        font.family: Theme.fUi; font.features: Theme.swaTnum
                                        font.pixelSize: Theme.instTRead
                                        font.weight: Theme.swaHeroW(Font.Bold)
                                        fontSizeMode: Text.HorizontalFit
                                        minimumPixelSize: Theme.instTTitle
                                    }
                                    SetPill { visible: board.pillShown && !board.pillInLine; text: boardPill.text; level: boardPill.level }
                                }
                                Text {
                                    renderType: Theme.textCrisp
                                    Layout.fillWidth: true
                                    textFormat: Text.PlainText
                                    text: board.modelData.detail
                                    color: FaceKit.instDim
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.instTCap
                                    wrapMode: Text.WordWrap
                                    maximumLineCount: 2
                                    elide: Text.ElideRight
                                }
                                BoardBody { key: board.modelData.key; Layout.fillWidth: true; Layout.fillHeight: true; Layout.topMargin: Theme.s1 }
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
            Late { place: 1; want: win.tab === "Updates"; anchors.fill: parent; sourceComponent: ColumnLayout {
                id: upPg
                Connections { target: win; function onKeysToPage(page) { if (page === "Updates") updList.forceActiveFocus(); }
                              function onUpdQueryChanged() { if (win.updQuery === "") updField.text = ""; } }
                Shortcut { sequences: ["Ctrl+F"]; enabled: win.visible && win.tab === "Updates"; onActivated: updField.focusField() }
                anchors.fill: parent
                visible: win.tab === "Updates"
                spacing: Theme.s4
                readonly property bool tall: upPg.height > upPg.width * 1.2
                // nothing waits: the room goes to what the last upgrade brought
                readonly property bool showLast: win.updRows.length === 0 && win.updQuery.length === 0 && win.lastTxRows.length > 0
                PageHead {
                    title: qsTr("Updates")
                    line: win.updFailed && !win.updLoaded ? qsTr("The update check could not be run.")
                          : !win.updLoaded ? qsTr("Asking the mirrors what is new…")
                          : (win.updateCount > 0 ? win.pl(win.updateCount, qsTr("update waiting"), qsTr("updates waiting")) : win.updSure ? qsTr("Up to date") : qsTr("None was found waiting, but the package log could not be read"))
                               + (win.upd.last_upgrade ? qsTr(" · last upgrade %1").arg(win.when(win.upd.last_upgrade)) : "")
                               + (win.updFailed ? " · " + win.older("upd") : "")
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
                    Layout.preferredHeight: win.cardH(upPg.height)
                    Layout.maximumHeight: win.cardH(upPg.height)
                    spacing: Theme.s4
                    Card {
                        kicker: qsTr("WAITING")
                        pipKind: win.updFailed ? "amber" : !win.updLoaded ? "off" : win.updateCount > 0 || !win.updSure || win.upd.kernel_restart_pending ? "amber" : "ice"
                        Reading {
                            text: win.boards[1].reading
                            line: win.updFailed ? win.updError : !win.updLoaded ? qsTr("Checking the mirrors…")
                                  : win.upd.kernel_restart_pending ? qsTr("Restart to finish the last update (kernel %1 still running)").arg(win.upd.running_kernel || "")
                                  : win.upd.restart_needed ? qsTr("These updates need a restart afterwards") : win.updateCount > 0 ? qsTr("None of them needs a restart") : win.boards[1].detail
                        }
                        Rows {
                            lines: { var p = win.upd.packages || [], sure = p.length > 0 || win.updSure, of = function (f) { return win.cell("upd", sure ? p.filter(f).length : ""); }; return [
                                win.row(qsTr("Need a restart"), of(function (x) { return x.restart; })),
                                win.row(qsTr("New main versions"), of(function (x) { return x.kind === "major"; })),
                                // without the Nyxus channel its count is a 0 that nobody counted
                                win.row(qsTr("From Nyxus"), win.cell("upd", win.upd.channel ? win.upd.nyxus_count : "")),
                                win.row(qsTr("Checked"), win.cell("upd", win.clock(win.upd.checked)))]; }
                        }
                    }
                    Card {
                        kicker: qsTr("AUTOMATIC")
                        pipKind: !win.updLoaded ? "off" : win.upd.autoupdate === "enabled" ? "ice" : "amber"
                        // "unknown" is said as unknown, never shown as "off" (T-0246)
                        Reading {
                            text: !win.updLoaded && !win.updFailed ? "…" : !win.updLoaded || !win.upd.autoupdate || win.upd.autoupdate === "unknown" ? qsTr("Not read") : win.upd.autoupdate === "enabled" ? qsTr("On") : qsTr("Off")
                            line: !win.updLoaded ? "" : win.upd.autoupdate === "enabled" ? qsTr("Snapshot before every update") : !win.upd.autoupdate || win.upd.autoupdate === "unknown" ? qsTr("Automatic updates could not be read") : qsTr("Updates wait for you")
                        }
                        Rows {
                            lines: [
                                win.row(qsTr("Next run"), win.cell("upd", win.upd.autoupdate === "enabled" ? win.nextRun(win.upd.autoupdate_next) : "")),
                                win.row(qsTr("Last upgrade"), win.cell("upd", win.upd.last_upgrade ? win.whenCap(win.upd.last_upgrade) : "")),
                                win.row(qsTr("Updated in 90 days"), win.cell("hist", win.pl(win.num(win.hist.total_upgraded), qsTr("package"), qsTr("packages")))),
                                win.row(qsTr("Upgrades in 90 days"), win.cell("hist", win.histRows.filter(function (t) { return (t.upgraded || []).length > 0; }).length))]
                        }
                    }
                    Card {
                        kicker: qsTr("FIRMWARE")
                        pipKind: !win.fw.loaded ? "off" : win.fw.ok && win.fwCount === 0 ? "ice" : "amber"
                        Reading {
                            text: !win.fw.loaded ? "…" : win.fw.missing ? qsTr("Not checked") : !win.fw.ok ? qsTr("Not read") : win.fwCount > 0 ? qsTr("%1 waiting").arg(win.fwCount) : qsTr("None offered")
                            lines: 3
                            line: !win.fw.loaded ? qsTr("Asking what the maker offers…")
                                  : win.fw.missing ? qsTr("Firmware updates are not checked: fwupd is not installed")
                                  : !win.fw.ok ? qsTr("Firmware updates could not be read: %1").arg(win.fw.error)
                                  : win.fwCount > 0 ? qsTr("Keep the charger in; the computer restarts to install it.") : qsTr("No firmware update offered by the maker")
                        }
                        Rows {
                            lines: win.fw.list.map(function (f) { return win.row(f.name, (f.from || "?") + " → " + f.to, true); }).concat([win.row(qsTr("Kernel running"), win.cell("upd", win.upd.running_kernel))])
                        }
                    }
                }
                GridLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    columns: upPg.tall ? 1 : upPg.width >= 1200 ? 3 : 2
                    columnSpacing: Theme.s4
                    rowSpacing: Theme.s4
                    Panel {
                        Layout.fillHeight: true
                        Layout.preferredWidth: 5
                        kicker: upPg.showLast ? qsTr("IN THE LAST UPGRADE") : qsTr("WAITING FOR YOU")
                        trailing: upPg.showLast ? win.whenCap(win.lastTx.when) : win.updFailed && win.updLoaded ? win.older("upd") : win.updLoaded && (win.updateCount > 0 || win.updSure) ? win.pl(win.updRows.length, qsTr("package"), qsTr("packages")) : ""
                        pipKind: !upPg.showLast && win.updateCount > 0 ? "amber" : "ice"
                        AppField {
                            id: updField
                            visible: win.updLoaded && (win.upd.packages || []).length > 0
                            Layout.fillWidth: true
                            hint: qsTr("Filter packages  (Ctrl+F)")
                            onEdited: function (t) { win.updQuery = t; }
                            input.Keys.onDownPressed: function (e) { updList.forceActiveFocus(); e.accepted = true; }
                            input.Keys.onEscapePressed: function (e) { if (updField.text.length) { updField.text = ""; win.updQuery = ""; } else updList.forceActiveFocus(); e.accepted = true; }
                        }
                        Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        ListView {
                            id: updList
                            anchors.fill: parent
                            visible: !upPg.showLast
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
                        ListView {
                            id: lastList
                            anchors.fill: parent
                            visible: upPg.showLast
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            model: win.lastTxRows
                            delegate: ListLine {
                                required property var modelData
                                width: lastList.width - Theme.s3
                                icon: "box"
                                title: modelData.name
                                sub: String(modelData.ver || "").replace(" -> ", "  →  ")
                                badge: modelData.what
                                onMenu: win.copyMenu(modelData.name, modelData.ver)
                            }
                        }
                        ScrollRail { flick: upPg.showLast ? lastList : updList; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom }
                        Empty {
                            visible: !upPg.showLast && win.updRows.length === 0 && (win.updLoaded || win.updFailed)
                            // "Nothing is waiting" is only said when the check ANSWERED that; a failed check says it failed
                            text: win.updFailed && !win.updLoaded ? qsTr("The update check could not be run.")
                                  : win.updQuery.length ? qsTr("No waiting update matches “%1”.").arg(win.updQuery)
                                  : win.updSure ? qsTr("Nothing is waiting. Everything installed is the newest version.") : qsTr("None was found waiting, but the package log could not be read, so this is not certain.")
                        }
                        }
                    }
                    Panel {
                        Layout.fillHeight: true
                        Layout.preferredWidth: 4
                        kicker: qsTr("HISTORY · 90 DAYS")
                        trailing: win.histLoaded ? (win.histFailed ? win.older("hist") : win.pl(win.histRows.length, qsTr("change"), qsTr("changes"))) : (win.histFailed ? qsTr("not read") : "…")
                        pipKind: win.histFailed ? "amber" : win.histLoaded ? "ice" : "off"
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
                                            spacing: Theme.s3
                                            Text {
                                                renderType: Theme.textCrisp
                                                Layout.fillWidth: true
                                                elide: Text.ElideRight
                                                textFormat: Text.PlainText
                                                text: win.whenCap(hr.modelData.when)
                                                color: Theme.swaTextValue
                                                font.family: Theme.fUi
                                                font.pixelSize: Theme.tLabel
                                            }
                                            Text {
                                                renderType: Theme.textCrisp
                                                textFormat: Text.PlainText
                                                text: win.txSummary(hr.modelData)
                                                color: hr.modelData.ok === false ? win.heatGlow : FaceKit.instMuted
                                                font.family: Theme.swaNum; font.features: Theme.swaTnum
                                                font.pixelSize: Theme.tMicro
                                            }
                                        }
                                        Text {
                                            renderType: Theme.textCrisp
                                            Layout.fillWidth: true
                                            textFormat: Text.PlainText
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
                            // a failed read says so — it is never shown as "0 changes"
                            Empty {
                                visible: win.histRows.length === 0 && (win.histLoaded || win.histFailed)
                                text: win.histLoaded ? qsTr("Nothing was installed, updated or removed in 90 days.") : qsTr("The update history could not be read.") + " " + win.histError
                            }
                        }
                    }
                    Panel {
                        visible: !upPg.tall && upPg.width >= 1200
                        Layout.fillHeight: true
                        Layout.preferredWidth: 3
                        kicker: qsTr("UPDATED MOST OFTEN")
                        trailing: win.histLoaded ? (win.histFailed ? win.older("hist") : qsTr("90 days")) : (win.histFailed ? qsTr("not read") : "…")
                        pipKind: win.histFailed ? "amber" : win.histLoaded ? "ice" : "off"
                        RowList { lines: win.oftenRows; note: win.histLoaded ? qsTr("Nothing was updated in 90 days.") : win.histFailed ? qsTr("The update history could not be read.") : "" }
                    }
                }
            } }

            // ── HEALTH: every check, its fix, what happens if you wait ─
            Late { place: 2; want: win.tab === "Health"; anchors.fill: parent; sourceComponent: ColumnLayout {
                id: hePg
                Connections { target: win; function onKeysToPage(page) { if (page === "Health") healthList.forceActiveFocus(); } }
                anchors.fill: parent
                visible: win.tab === "Health"
                spacing: Theme.s4
                // the check picked in the list; at first the one that needs you most
                readonly property bool busy: !!hePg.one && win.checkRank(hePg.one) < 2
                readonly property int topH: hePg.busy ? win.cardH(hePg.height) + Theme.s8 : 128
                readonly property var one: win.healthRows[Math.min(healthList.sel, win.healthRows.length - 1)] || null
                PageHead {
                    title: qsTr("Health")
                    line: win.healthFailed && !win.healthLoaded ? qsTr("The health checks could not be run.")
                          : !win.healthLoaded ? qsTr("Running the checks…")
                          : qsTr("%1 fine · %2 to look at · %3 failing · %4 check").arg(win.healthOk).arg(win.healthWarn).arg(win.healthFail).arg(win.health.full ? qsTr("full") : qsTr("quick"))
                            + (win.healthFailed ? qsTr(" · the last run failed: %1").arg(win.healthError || qsTr("no answer")) : "")
                    AppSeg {
                        small: true
                        options: [{ value: false, label: qsTr("All") }, { value: true, label: qsTr("Problems") }]
                        value: win.healthOnlyProblems
                        onSelected: function (v) { win.healthOnlyProblems = v; }
                    }
                    IceBtn { text: qsTr("Run again"); busy: healthProc.running && !win.healthFullRun; onTapped: win.runHealth(false) }
                    IceBtn { text: qsTr("Full check"); busy: healthProc.running && win.healthFullRun; onTapped: win.runHealth(true) }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.preferredHeight: hePg.topH
                    Layout.maximumHeight: hePg.topH
                    spacing: Theme.s4
                    Card {
                        kicker: qsTr("RESULT")
                        pipKind: win.healthFailed ? "amber" : !win.healthLoaded ? "off" : win.healthFail + win.healthWarn > 0 ? "amber" : "ice"
                        Reading {
                            text: win.boards[3].reading
                            lines: 3
                            line: win.healthFailed ? win.healthError : win.healthLoaded ? qsTr("%1 of %2 checks fine").arg(win.healthOk).arg(win.checks.length) : ""
                        }
                        Rows {
                            lines: (hePg.busy ? [win.row(qsTr("Failing"), win.cell("health", win.healthFail), win.healthFail > 0), win.row(qsTr("To look at"), win.cell("health", win.healthWarn), win.healthWarn > 0)] : []).concat([
                                    win.row(qsTr("Kind of check"), win.cell("health", win.health.full ? qsTr("full") : qsTr("quick"))), win.row(qsTr("Checked"), win.cell("health", win.clock(win.health.generated)))])
                        }
                    }
                    Card {
                        visible: !!hePg.one
                        Layout.preferredWidth: 2
                        kicker: hePg.busy ? qsTr("WHAT TO DO") : qsTr("THIS CHECK")
                        trailing: !hePg.one ? "" : win.checkWord(hePg.one)
                        pipKind: !hePg.one ? "off" : win.checkRank(hePg.one) < 2 ? "amber" : "ice"
                        Reading { text: hePg.one ? win.checkName(hePg.one) : ""; line: hePg.one ? String(hePg.one.detail || "") : "" }
                        Item {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            Flickable {
                                id: fixFlick
                                anchors.fill: parent
                                clip: true
                                boundsBehavior: Flickable.StopAtBounds
                                contentHeight: fixCol.implicitHeight
                                ColumnLayout {
                                    id: fixCol
                                    width: fixFlick.width - Theme.s4
                                    spacing: 0
                                    PropLine { labelW: 72; visible: value !== ""; label: qsTr("Fix"); value: hePg.one && win.checkRank(hePg.one) < 2 ? String(hePg.one.fix || "") : "" }
                                    PropLine { labelW: 72; visible: value !== ""; label: qsTr("If you wait"); value: hePg.one ? String(hePg.one.if_ignored || "") : ""; warn: true }
                                    PropLine { labelW: 72; visible: !!hePg.one && win.checkRank(hePg.one) === 2; label: qsTr("What to do"); value: qsTr("Nothing, this check is fine") }
                                }
                            }
                            ScrollRail { flick: fixFlick; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom }
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Theme.s2
                            visible: !!hePg.one && win.checkRank(hePg.one) < 2
                            IceBtn { visible: !!hePg.one && String(hePg.one.fix || "") !== ""; text: qsTr("Copy the fix"); onTapped: win.copySay(String(hePg.one.fix), qsTr("Fix copied")) }
                            IceBtn { text: qsTr("Health in Settings"); onTapped: win.settings("health") }
                            Item { Layout.fillWidth: true }
                        }
                    }
                }
                Panel {
                    Layout.fillHeight: true
                    kicker: win.healthOnlyProblems ? qsTr("PROBLEMS") : qsTr("CHECKS")
                    trailing: win.healthFailed && win.healthLoaded ? win.older("health") : win.healthLoaded ? String(win.healthRows.length) : ""
                    pipKind: win.healthFailed ? "amber" : win.healthLoaded ? "ice" : "off"
                    Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        GridView {
                            id: healthList
                            anchors.fill: parent
                            clip: true
                            activeFocusOnTab: true
                            keyNavigationEnabled: false
                            boundsBehavior: Flickable.StopAtBounds
                            readonly property int cols: healthList.width >= 1200 ? 3 : healthList.width >= 600 ? 2 : 1
                            cellWidth: Math.floor((healthList.width - Theme.s3) / healthList.cols)
                            cellHeight: win.shareH(healthList.height, win.healthRows.length, healthList.cols)
                            model: win.healthRows
                            property int sel: 0
                            function go(i) { healthList.sel = Math.max(0, Math.min(win.healthRows.length - 1, i)); healthList.positionViewAtIndex(healthList.sel, GridView.Contain); }
                            Keys.onPressed: function (ev) {
                                var n = win.healthRows.length, r = win.healthRows[healthList.sel];
                                if (ev.key === Qt.Key_Down) healthList.go(healthList.sel + healthList.cols);
                                else if (ev.key === Qt.Key_Up) healthList.go(healthList.sel - healthList.cols);
                                else if (ev.key === Qt.Key_Right) healthList.go(healthList.sel + 1);
                                else if (ev.key === Qt.Key_Left) healthList.go(healthList.sel - 1);
                                else if (ev.key === Qt.Key_Home) healthList.go(0);
                                else if (ev.key === Qt.Key_End) healthList.go(n - 1);
                                else if ((ev.modifiers & Qt.ControlModifier) && ev.key === Qt.Key_C && r) win.copyText(win.checkText(r));
                                else if ((ev.key === Qt.Key_Menu || (ev.key === Qt.Key_F10 && (ev.modifiers & Qt.ShiftModifier))) && r) win.checkMenu(r);
                                else return;
                                ev.accepted = true;
                            }
                            delegate: ListLine {
                                required property var modelData
                                required property int index
                                width: healthList.cellWidth - Theme.s2
                                height: healthList.cellHeight
                                icon: win.checkRank(modelData) < 2 ? "warn" : "check"
                                title: win.checkName(modelData)
                                sub: String(modelData.detail || "")
                                value: win.checkRank(modelData) < 2 ? win.checkWord(modelData) : ""
                                warn: win.checkRank(modelData) < 2
                                selected: healthList.sel === index
                                onClicked: function (m) { healthList.forceActiveFocus(); healthList.sel = index; }
                                onMenu: { healthList.sel = index; win.checkMenu(modelData); }
                            }
                        }
                        ScrollRail { flick: healthList; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom }
                        Empty {
                            visible: win.healthRows.length === 0
                            // "no problem" is only said by checks that answered, in their newest run
                            text: win.healthFailed ? qsTr("The checks gave no answer, so nothing is known about them.") : !win.healthLoaded ? qsTr("Running the checks…")
                                  : win.healthOnlyProblems ? qsTr("No check has a problem.") : qsTr("No check answered.")
                        }
                    }
                }
            } }

            // ── BACKUP: runs, snapshots, the log ─────────────────────
            Late { place: 3; want: win.tab === "Backup"; anchors.fill: parent; sourceComponent: ColumnLayout {
                id: bkPg
                anchors.fill: parent
                visible: win.tab === "Backup"
                spacing: Theme.s4
                readonly property bool tall: bkPg.height > bkPg.width * 1.2
                readonly property bool wide: !bkPg.tall && bkPg.width >= 1200
                PageHead {
                    title: qsTr("Backup")
                    // "no tool" is only said when the tool is truly absent; a failed read says it failed, with the reason
                    line: win.bkFailed && !win.bkLoaded ? qsTr("The backup record could not be read.")
                          : !win.bkLoaded ? qsTr("Reading the backup record…")
                          : (win.backupHadRun ? qsTr("Last backup %1 · %2 · %3 files → %4").arg(win.when(win.lastRun.when)).arg(win.bytes(win.lastRun.bytes))
                                                  .arg(Number(win.lastRun.files || 0).toLocaleString(Qt.locale(), "f", 0)).arg((win.lastRun.targets || []).join(", "))
                             : (win.backupToolMissing ? qsTr("No off-disk backup tool on this machine")
                                : (win.backupUnavailable ? qsTr("The backup record could not be read.")
                                   : qsTr("No backup has run yet"))))
                            + (win.bkFailed ? " · " + win.older("bk") : "")
                    IceBtn { text: bkProc.running ? qsTr("Reading…") : qsTr("Read again"); busy: bkProc.running; onTapped: win.kick(bkProc) }
                    IceBtn { text: qsTr("Back up in Settings"); primary: !win.backupHadRun || !win.backupLastOk; onTapped: win.settings("backup") }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.preferredHeight: win.cardH(bkPg.height)
                    Layout.maximumHeight: win.cardH(bkPg.height)
                    spacing: Theme.s4
                    Card {
                        kicker: qsTr("LAST BACKUP")
                        pipKind: win.bkFailed || (win.bkLoaded && !win.boards[2].ok) ? "amber" : win.bkLoaded ? "ice" : "off"
                        Reading { text: win.boards[2].reading; line: win.boards[2].detail; lines: 3 }
                        Rows {
                            lines: [win.row(qsTr("Files copied"), win.cell("bk", win.backupHadRun ? win.num(win.lastRun.files) : "")), win.row(qsTr("Copied"), win.cell("bk", win.backupHadRun ? (win.lastRun.sets || []).join(", ") : "")),
                                    win.row(qsTr("Went to"), win.cell("bk", win.backupHadRun ? (win.lastRun.targets || []).join(", ") : "")), win.row(qsTr("Skipped"), win.cell("bk", win.backupHadRun && win.lastRun.skipped !== undefined ? win.num(win.lastRun.skipped) : ""))]
                        }
                    }
                    Card {
                        kicker: qsTr("WHERE IT GOES")
                        pipKind: !win.bkStatus ? "off" : win.bkTargets.length > 0 && win.bkTargets.every(function (t) { return t.reachable; }) ? "ice" : "amber"
                        Reading {
                            text: win.bkFailed && !win.bkLoaded || win.backupUnavailable ? (win.backupToolMissing ? qsTr("Unavailable") : qsTr("Not read")) : !win.bkLoaded ? "…" : win.bkTargets.length === 0 ? qsTr("Nowhere yet")
                                  : qsTr("%1 of %2 connected").arg(win.bkTargets.filter(function (t) { return t.reachable; }).length).arg(win.bkTargets.length)
                            line: win.bkStatus && win.bkTargets.length === 0 ? qsTr("Settings › Backup sets a disk or another computer") : ""
                        }
                        Rows {
                            lines: win.bkTargets.length ? win.bkTargets.map(function (t) { return win.row(String(t.name || t.label || t.path || ""), t.reachable ? qsTr("connected") : String(t.why || qsTr("not connected")), !t.reachable); })
                                   : [win.row(qsTr("Destinations"), win.cell("bk", "")), win.row(qsTr("What is copied"), win.cell("bk", ""))]
                        }
                    }
                    Card {
                        kicker: qsTr("EVERY DAY")
                        pipKind: !win.bkStatus ? "off" : win.bkTimerOn ? "ice" : "amber"
                        Reading {
                            text: win.bkFailed && !win.bkLoaded || win.backupUnavailable ? (win.backupToolMissing ? qsTr("Unavailable") : qsTr("Not read")) : !win.bkLoaded ? "…" : win.bkTimerOn ? qsTr("On") : qsTr("No timer seen")
                            line: win.bkTimerOn && win.nextRun(win.bkStatus.schedule.next) !== "—" ? qsTr("Next run %1").arg(win.nextRun(win.bkStatus.schedule.next)) : ""
                        }
                        Rows {
                            lines: { var d = win.bkDays || []; return [
                                win.row(qsTr("Days backed up"), win.cell("bk", win.bkDays ? qsTr("%1 of 14").arg(d.filter(function (x) { return x.done > 0; }).length) : "")),
                                win.row(qsTr("Days with a failure"), win.cell("bk", win.bkDays ? d.filter(function (x) { return x.failed > 0; }).length : ""), d.some(function (x) { return x.failed > 0; })),
                                win.row(qsTr("Newest snapshot"), win.cell("bk", win.snapNewest !== "" ? win.whenCap(win.snapNewest) : ""))]; }
                        }
                    }
                }
                GridLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    columns: bkPg.wide ? 3 : bkPg.tall ? 1 : 2
                    columnSpacing: Theme.s4
                    rowSpacing: Theme.s4
                    Panel {
                        id: runsPanel
                        Layout.fillHeight: true
                        Layout.preferredWidth: 3
                        Layout.preferredHeight: 5
                        kicker: qsTr("RUNS")
                        trailing: win.bkFailed && win.bkLoaded ? win.older("bk") : win.bkRuns.length ? qsTr("%1 of the last %2 worked").arg(win.bkRuns.filter(function (r) { return r.ok; }).length).arg(win.bkRuns.length) : ""
                        pipKind: win.backupHadRun ? (win.backupLastOk && !win.bkFailed ? "ice" : "amber") : "off"
                        // a bar for a day: how much was copied; warm when a run failed; a day without a run has none
                        Bars {
                            Layout.fillWidth: true
                            Layout.preferredHeight: Math.max(64, Math.min(200, Math.round(runsPanel.height * 0.42)))
                            visible: win.bkCols.length > 0 && runsPanel.height >= 150
                            cols: win.bkCols
                        }
                        RowList {
                            visible: win.bkRuns.length > 0
                            lines: win.bkRuns.slice().reverse().map(function (r) { return win.row(win.whenCap(r.when), r.ok ? qsTr("%1 · %2").arg(win.bytes(r.bytes)).arg(win.pl(win.num(r.files), qsTr("file"), qsTr("files"))) : qsTr("failed"), !r.ok); })
                        }
                        Item {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            visible: win.bkRuns.length === 0
                            Empty {
                                visible: win.bkLoaded || win.bkFailed
                                text: win.backupToolMissing ? qsTr("There is no off-disk backup tool on this machine.")
                                      : win.backupUnavailable || !win.bkLoaded ? qsTr("The backup record could not be read, so no run can be shown.")
                                      : qsTr("No backup has run yet. Settings › Backup starts one and sets where it goes; every run then shows here with its size.")
                            }
                        }
                    }
                    Panel {
                        Layout.fillHeight: true
                        Layout.preferredWidth: 2
                        Layout.preferredHeight: 5
                        kicker: qsTr("SNAPSHOTS")
                        trailing: win.snaps.length ? win.snapWords : (win.snapshotsUnavailable ? qsTr("not read") : "")
                        pipKind: win.snapsDark ? "amber" : win.snaps.length ? "ice" : "off"
                        RowList {
                            visible: win.snaps.length > 0
                            lines: win.snaps.slice().sort(function (a, b) { return String(b.date).localeCompare(String(a.date)); }).map(function (x) { return win.row(win.whenCap(x.date), (x.description || x.type || "") + " · " + x.config); })
                        }
                        Item {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            visible: win.snaps.length === 0
                            Empty {
                                // "No snapshots yet." is only said once the read ANSWERED and found none
                                text: !win.bkLoaded ? (win.bkFailed ? qsTr("The snapshots could not be read.") : qsTr("Reading…"))
                                      : win.snapsDark ? (win.bk.snapshots_error ? win.plainWhy(win.bk.snapshots_error, "bk") : qsTr("The list of snapshots could not be read.")) + " " + qsTr("Snapshots are still taken before and after every update; Settings › Backup lists and restores them.")
                                      : win.bk.snapper_missing ? qsTr("Snapshots are not listed here: snapper is not installed.")
                                      : qsTr("No snapshots yet.")
                            }
                        }
                    }
                    Panel {
                        Layout.fillHeight: true
                        Layout.preferredWidth: bkPg.wide ? 3 : 1
                        Layout.preferredHeight: 3
                        Layout.columnSpan: bkPg.wide || bkPg.tall ? 1 : 2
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
                                onContentHeightChanged: contentY = Math.max(0, contentHeight - height)
                                onHeightChanged: contentY = Math.max(0, contentHeight - height)
                                TextEdit {
                                    renderType: Theme.textCrisp
                                    id: logText
                                    width: parent.width - Theme.s4
                                    readOnly: true
                                    selectByMouse: true
                                    // loading, unreadable and failed each say so — only a read, empty log is called empty
                                    text: !win.bkLoaded ? (win.bkFailed ? qsTr("The backup log could not be read.") : qsTr("Reading the log…"))
                                          : ((win.bk.log_tail || []).join("\n")
                                             || (win.bk.log_error ? qsTr("The log could not be read: %1").arg(win.plainWhy(win.bk.log_error, "bk")) : win.backupUnavailable ? qsTr("The log was not read: the backup tool did not say where it is.") : qsTr("The log is empty.")))
                                    color: FaceKit.instMuted
                                    font.family: Theme.fNum
                                    font.pixelSize: Theme.tMicro
                                    wrapMode: TextEdit.WrapAnywhere
                                    FieldMenu { target: logText }
                                }
                            }
                            ScrollRail { flick: logFlick; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom }
                        }
                    }
                }
            } }

            // ── PROTECTION: definitions, the last scan, the held files, history ──
            Late { place: 4; want: win.tab === "Protection"; anchors.fill: parent; sourceComponent: ColumnLayout {
                id: prPg
                Connections { target: win; function onKeysToPage(page) { if (page === "Protection") vaultList.forceActiveFocus(); } }
                Shortcut { sequences: ["Ctrl+F"]; enabled: win.visible && win.tab === "Protection"; onActivated: vaultField.focusField() }
                anchors.fill: parent
                visible: win.tab === "Protection"
                spacing: Theme.s4
                readonly property bool tall: prPg.height > prPg.width * 1.2
                readonly property bool holds: win.vault.length > 0
                PageHead {
                    title: qsTr("Protection")
                    // "not installed" is only said when the helper SAW it is absent; any other failure says it failed, with the reason
                    line: win.protFailed && !win.protLoaded ? (win.protMissing ? qsTr("The scanner is not installed on this machine") : qsTr("The scanner could not be read."))
                          : !win.protLoaded ? qsTr("Asking the scanner…")
                          : (win.quarantineCount > 0 ? win.pl(win.quarantineCount, qsTr("file held for your decision"), qsTr("files held for your decision"))
                             : (win.prot.vault_error ? qsTr("The held files could not be read") : qsTr("Nothing is held")))
                               + (win.lastScan ? qsTr(" · last scan %1").arg(win.when(win.lastScan.finished)) : qsTr(" · never scanned"))
                               + (win.defs.present ? qsTr(" · definitions %1").arg(win.defAge) : (win.defsDark ? qsTr(" · definitions not read") : qsTr(" · no definitions")))
                               + (win.prot.history_error ? qsTr(" · history not read") : "")
                               + (win.protFailed ? " · " + win.older("prot") : "")
                    IceBtn { text: protProc.running ? qsTr("Checking…") : qsTr("Check now"); busy: protProc.running; onTapped: win.kick(protProc) }
                    IceBtn { text: qsTr("Scan in Settings"); primary: win.protLoaded && !win.lastScan; onTapped: win.settings("security") }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.preferredHeight: win.cardH(prPg.height)
                    Layout.maximumHeight: win.cardH(prPg.height)
                    spacing: Theme.s4
                    Card {
                        kicker: qsTr("DEFINITIONS")
                        pipKind: !win.protLoaded ? (win.protFailed ? "amber" : "off") : win.defs.present && (win.defs.days || 0) <= 7 && !win.protFailed ? "ice" : "amber"
                        Reading {
                            text: !win.protLoaded ? (win.protFailed ? (win.protMissing ? qsTr("Unavailable") : qsTr("Not read")) : "…") : win.defs.present ? win.defAgeCap : win.defsDark ? qsTr("Not read") : qsTr("None")
                            line: !win.protLoaded ? (win.protFailed ? (win.protMissing ? qsTr("nyxus-hemera is not installed") : win.protError) : "") : win.defs.present ? ((win.defs.days || 0) > 7 ? qsTr("Older than a week") : "") : win.defsDark ? "" : qsTr("A scan needs them")
                        }
                        Rows {
                            lines: [win.row(qsTr("Newest"), win.cell("prot", win.defs.newest ? win.whenCap(win.defs.newest) : "")), win.row(qsTr("Signature files"), win.cell("prot", win.defs.present ? win.num(win.defs.files) : "")),
                                    win.row(qsTr("Scanner"), win.cell("prot", win.protStatus.scanner === true ? qsTr("installed") : win.protStatus.scanner === false ? qsTr("not installed") : "")), win.row(qsTr("Scans on record"), win.cell("prot", win.prot.history_error ? qsTr("not read") : win.protHistory.filter(function (e) { return e.event === "scan-complete"; }).length))]
                        }
                    }
                    Card {
                        kicker: qsTr("LAST SCAN")
                        trailing: win.lastScan ? String(win.lastScan.kind || "") + (win.lastScan.partial ? qsTr(" · partial") : "") : ""
                        pipKind: !win.protLoaded ? "off" : !win.lastScan || Number(win.lastScan.findings) > 0 || win.lastScan.partial || win.protFailed ? "amber" : "ice"
                        Reading {
                            text: !win.protLoaded ? (win.protFailed ? "—" : "…") : !win.lastScan ? qsTr("Never scanned") : win.lastScan.findings > 0 ? qsTr("%1 found").arg(win.num(win.lastScan.findings)) : win.capital(String(win.lastScan.result || "").replace(/-/g, " ")) || "—"
                            line: win.lastScan ? win.whenCap(win.lastScan.finished) : ""
                        }
                        Rows {
                            lines: { var l = win.lastScan || {}; return [
                                win.row(qsTr("Files checked"), win.cell("prot", win.lastScan ? win.num(l.files) : "")), win.row(qsTr("Took"), win.cell("prot", win.lastScan && l.started ? win.span(l.finished - l.started) : "")),
                                win.row(qsTr("Found"), win.cell("prot", win.lastScan ? win.num(l.findings) : ""), l.findings > 0), win.row(qsTr("Could not be checked"), win.cell("prot", win.lastScan && l.unreadable !== undefined ? win.num(l.unreadable) : ""))]; }
                        }
                    }
                    Card {
                        kicker: qsTr("HELD FILES")
                        pipKind: !win.protLoaded ? "off" : win.prot.vault_error || win.quarantineCount > 0 || win.protFailed ? "amber" : "ice"
                        Reading {
                            // "Nothing" is only said when the vault list ANSWERED that; a failed list says it failed
                            text: !win.protLoaded ? (win.protFailed ? "—" : "…") : win.prot.vault_error ? qsTr("Not read") : win.quarantineCount > 0 ? qsTr("%1 held").arg(win.quarantineCount) : qsTr("Nothing held")
                            lines: 3
                            line: !win.protLoaded ? "" : win.prot.vault_error ? win.plainWhy(win.prot.vault_error, "prot") : win.quarantineCount > 0 ? qsTr("They wait for your decision") : qsTr("What a scan finds waits here, it is never deleted on its own")
                        }
                        Rows {
                            lines: { var v = win.protStatus.vault || {}; return [
                                win.row(qsTr("Kept isolated"), win.cell("prot", win.prot.vault_error ? "" : win.vault.filter(function (x) { return x.state === "kept"; }).length)),
                                win.row(qsTr("In the vault"), win.cell("prot", typeof v.total === "number" ? v.total : ""))]; }
                        }
                    }
                }
                GridLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    columns: prPg.tall || !prPg.holds ? 1 : 2
                    columnSpacing: Theme.s4
                    rowSpacing: Theme.s4
                    // the vault queue — the one place a person decides
                    Panel {
                        visible: prPg.holds
                        Layout.fillHeight: true
                        Layout.preferredWidth: 3
                        kicker: qsTr("WAITING FOR YOU")
                        trailing: win.protFailed ? win.older("prot") : ""
                        pipKind: "amber"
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
                                textFormat: Text.PlainText
                                text: win.vaultQuery.length ? qsTr("%1 of %2").arg(win.vaultRows.length).arg(win.vault.length) : win.pl(win.vault.length, qsTr("file"), qsTr("files"))
                                color: FaceKit.instMuted
                                font.family: Theme.swaNum; font.features: Theme.swaTnum
                                font.pixelSize: Theme.tMicro
                            }
                        }
                        Item {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            ListView {
                                id: vaultList
                                anchors.fill: parent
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
                            ScrollRail { flick: vaultList; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom }
                            Empty { visible: win.vaultRows.length === 0; text: qsTr("No held file matches “%1”.").arg(win.vaultQuery) }
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Theme.s3
                            visible: win.vaultRows.length > 0
                            Text {
                                renderType: Theme.textCrisp
                                Layout.fillWidth: true
                                textFormat: Text.PlainText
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
                    Panel {
                        Layout.fillHeight: true
                        Layout.preferredWidth: 2
                        kicker: qsTr("HISTORY")
                        trailing: !win.protLoaded ? "" : win.protFailed ? win.older("prot") : (win.prot.history_error ? qsTr("not read") : win.pl((win.prot.history || []).length, qsTr("event"), qsTr("events")))
                        pipKind: !win.protLoaded ? "off" : (win.prot.history_error || win.protFailed ? "amber" : "ice")
                        Item {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            GridView {
                                id: protHist
                                anchors.fill: parent
                                clip: true
                                boundsBehavior: Flickable.StopAtBounds
                                readonly property int cols: protHist.width >= 1200 ? 3 : protHist.width >= 600 ? 2 : 1
                                cellWidth: Math.floor((protHist.width - Theme.s3) / protHist.cols)
                                cellHeight: win.shareH(protHist.height, win.protHistory.length, protHist.cols)
                                model: win.protHistory
                                delegate: ListLine {
                                    required property var modelData
                                    width: protHist.cellWidth - Theme.s2
                                    height: protHist.cellHeight
                                    icon: modelData.event === "quarantine" ? "shield" : (modelData.event === "scan-complete" ? (modelData.findings > 0 ? "warn" : "check") : "info")
                                    title: win.protEventTitle(modelData)
                                    sub: win.whenCap(modelData.ts) + (modelData.event === "scan-complete" ? "  ·  " + win.pl(win.num(modelData.files), qsTr("file"), qsTr("files")) : "") + (modelData.signature ? "  ·  " + modelData.signature : "") + (modelData.reason ? "  ·  " + modelData.reason : "")
                                    value: modelData.event === "scan-complete" && modelData.kind ? String(modelData.kind) : ""
                                    onMenu: Menu.openAtPointer([{ label: qsTr("Copy this event"), icon: "clip", action: function () { win.copyText(win.protEventTitle(modelData) + " — " + win.when(modelData.ts) + (modelData.origin ? "\n" + modelData.origin : "")); } }], null, qsTr("Protection history"), 0, 0)
                                }
                            }
                            ScrollRail { flick: protHist; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom }
                            Empty {
                                visible: win.protHistory.length === 0 && (win.protLoaded || win.protFailed)
                                text: !win.protLoaded || win.prot.history_error ? (win.protMissing ? qsTr("The scanner is not installed, so there is no history.") : qsTr("The history could not be read.")) : qsTr("No scan has run yet. Each scan and each held file is written down here.")
                            }
                        }
                    }
                }
            } }

            // ── CHANGES: what changed before it broke, and which settings changed ──
            Late { place: 5; want: win.tab === "Changes"; anchors.fill: parent; sourceComponent: ColumnLayout {
                id: chPg
                Connections { target: win; function onKeysToPage(page) { if (page === "Changes") setList.forceActiveFocus(); } }
                anchors.fill: parent
                visible: win.tab === "Changes"
                spacing: Theme.s4
                readonly property bool tall: chPg.height > chPg.width * 1.2 || chPg.width < 640
                // once the comparison answered that nothing broke, its card says so and the list gives its room away
                readonly property bool calm: win.susLoaded && !win.susFailed && win.susRows.length === 0 && !win.logDark
                PageHead {
                    title: qsTr("Changes")
                    line: win.undoLine !== "" ? win.undoLine
                          : win.susFailed && !win.susLoaded ? qsTr("The update record could not be read.")
                          : !win.susLoaded ? qsTr("Comparing the last two weeks with the updates…")
                          : qsTr("What changed shortly before something broke, and who changed which setting") + (win.susFailed ? " · " + win.older("sus") : "")
                    IceBtn { visible: win.undoLine !== "" && !win.undoJob.busy; text: qsTr("Open Updates"); onTapped: win.settings("updates") }
                    IceBtn { text: susProc.running ? qsTr("Looking…") : qsTr("Look again"); busy: susProc.running; onTapped: win.kick(susProc) }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.preferredHeight: win.cardH(chPg.height)
                    Layout.maximumHeight: win.cardH(chPg.height)
                    spacing: Theme.s4
                    Card {
                        kicker: qsTr("WHAT BROKE")
                        pipKind: win.susFailed ? "amber" : !win.susLoaded ? "off" : win.susBroke > 0 || win.logDark ? "amber" : "ice"
                        Reading {
                            text: !win.susLoaded ? (win.susFailed ? qsTr("Not read") : "…") : win.susBroke > 0 ? win.pl(win.susBroke, qsTr("thing"), qsTr("things")) : win.logDark ? qsTr("Not read") : qsTr("Nothing")
                            line: !win.susLoaded ? win.susError : win.susBroke === 0 && win.logDark ? qsTr("The system log was not read") : qsTr("In the last 14 days")
                        }
                        Rows {
                            lines: [win.row(qsTr("After an update"), win.cell("sus", (win.sus.problems || []).length)), win.row(qsTr("No update before it"), win.cell("sus", (win.sus.quiet || []).length))]
                                   .concat((win.sus.problems || []).concat(win.sus.quiet || []).map(function (p) { return win.row(p.name, win.pl(p.count, qsTr("time"), qsTr("times")), true); }))
                        }
                    }
                    Card {
                        kicker: qsTr("LAST UPDATE")
                        pipKind: win.susFailed ? "amber" : win.susLoaded && win.sus.last ? "ice" : "off"
                        Reading {
                            text: !win.susLoaded ? (win.susFailed ? qsTr("Not read") : "…") : win.sus.last ? win.whenCap(win.sus.last.ts) : qsTr("None found")
                            line: win.susLoaded && win.sus.last && win.sus.last.count ? qsTr("It changed %1").arg(win.pl(win.sus.last.count, qsTr("package"), qsTr("packages"))) : ""
                        }
                        Rows {
                            lines: { var l = win.sus.last || {}; return [
                                win.row(qsTr("Can be undone"), win.cell("sus", !win.sus.last ? "" : l.undo === "ok" ? qsTr("yes") : qsTr("no"))),
                                win.row(qsTr("Changed the kernel"), win.cell("sus", !win.sus.last ? "" : l.kernel === true ? qsTr("yes") : qsTr("no"))),
                                win.row(qsTr("Upgrades in 14 days"), win.cell("rel", win.relDark("updates") ? qsTr("not read") : win.relUpdates.length))]; }
                        }
                    }
                    Card {
                        kicker: qsTr("SETTINGS")
                        pipKind: SettingsStore.recording ? "ice" : "off"
                        Reading {
                            text: !SettingsStore.recording ? qsTr("Not kept") : win.setRows.length === 0 ? qsTr("No change") : win.pl(win.setRows.length, qsTr("change"), qsTr("changes"))
                            line: SettingsStore.recording ? qsTr("Kept on this computer for 90 days") : qsTr("Changes to settings are not written down.")
                        }
                        Item { Layout.fillHeight: true }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Theme.s2
                            IceBtn { visible: win.setRows.length > 0; text: qsTr("Clear"); onTapped: ask.show({ title: qsTr("Clear the list of changes?"), body: qsTr("The settings stay as they are. Changes made until now can not be undone from here any more."), choices: [{ id: "go", label: qsTr("Clear"), danger: true }] }, function (c) { if (c === "go") SettingsStore.clearHistory(); }) }
                            IceBtn {
                                text: SettingsStore.recording ? qsTr("Turn off") : qsTr("Turn on")
                                onTapped: {
                                    if (!SettingsStore.recording) { SettingsStore.setValue("settings_history", true); return; }
                                    ask.show({ title: qsTr("Stop writing down changes?"), body: qsTr("The list is emptied, and later changes are not written down until you turn it on again."), choices: [{ id: "go", label: qsTr("Turn off"), danger: true }] },
                                             function (c) { if (c === "go") SettingsStore.setValue("settings_history", false); });
                                }
                            }
                            Item { Layout.fillWidth: true }
                        }
                    }
                }
                GridLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    id: chGrid
                    columns: !chPg.tall && win.setRows.length > 0 ? 2 : 1
                    columnSpacing: Theme.s4
                    rowSpacing: Theme.s4
                    Panel {
                        id: susPanel
                        visible: !chPg.calm
                        Layout.columnSpan: chGrid.columns
                        Layout.preferredHeight: susPanel.chrome + (win.susRows.length ? Math.min(Math.round(chGrid.height * 0.55), susList.contentHeight + Theme.s2) : susNote.implicitHeight + Theme.s4)
                        kicker: qsTr("BEFORE IT BROKE")
                        trailing: qsTr("hints, not proof")
                        pipKind: !win.susLoaded ? "off" : win.susRows.length > 0 ? "amber" : "ice"
                        Item {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            ListView {
                                id: susList
                                objectName: "suspects"
                                anchors.fill: parent
                                clip: true
                                spacing: Theme.s2
                                cacheBuffer: 4000
                                boundsBehavior: Flickable.StopAtBounds
                                model: win.susRows
                                delegate: Item {
                                    id: su
                                    required property var modelData
                                    readonly property var s: su.modelData.s || ({})
                                    width: susList.width - Theme.s3
                                    height: suCol.implicitHeight + (su.modelData.head ? Theme.s4 : Theme.s2)
                                    ColumnLayout {
                                        id: suCol
                                        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: su.modelData.head ? 0 : Theme.s4 }
                                        spacing: 1
                                        Text {
                                            renderType: Theme.textCrisp
                                            Layout.fillWidth: true
                                            textFormat: Text.PlainText
                                            text: su.modelData.head ? win.susTitle(su.modelData.p) : su.s.name + (su.s.from ? "  " + su.s.from + " → " + su.s.to : "  " + su.s.to)
                                            color: su.modelData.head ? win.heatGlow : Theme.swaTextValue
                                            font.family: Theme.fUi
                                            font.pixelSize: Theme.tLabel
                                            font.weight: su.modelData.head ? Font.DemiBold : Font.Normal
                                            elide: Text.ElideRight
                                        }
                                        Text {
                                            renderType: Theme.textCrisp
                                            Layout.fillWidth: true
                                            textFormat: Text.PlainText
                                            text: su.modelData.head ? qsTr("Since %1").arg(win.when(su.modelData.p.first)) + (su.modelData.quiet ? " · " + qsTr("no update shortly before it has to do with it") : "")
                                                                    : win.whenCap(su.s.when) + " · " + su.s.why + (su.s.no && !su.s.undo ? ". " + su.s.no : "")
                                            color: FaceKit.instMuted
                                            font.family: Theme.fUi
                                            font.pixelSize: Theme.tCaption
                                            wrapMode: Text.WordWrap
                                        }
                                        RowLayout {
                                            visible: !su.modelData.head && (!!su.s.files || !!su.s.undo)
                                            spacing: Theme.s2
                                            IceBtn { visible: !!su.s.files; enabled: !win.undoJob.busy; text: qsTr("Put %1 back").arg(su.s.from || ""); onTapped: win.askDown(su.s) }
                                            IceBtn { visible: !!su.s.undo; enabled: !win.undoJob.busy; text: qsTr("Undo the whole update"); onTapped: win.askUndo(su.s) }
                                        }
                                    }
                                }
                            }
                            ScrollRail { flick: susList; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom }
                            Text {
                                id: susNote
                                renderType: Theme.textCrisp
                                anchors.centerIn: parent
                                width: parent.width - Theme.s6
                                horizontalAlignment: Text.AlignHCenter
                                wrapMode: Text.WordWrap
                                visible: (win.susLoaded || win.susFailed) && win.susRows.length === 0
                                textFormat: Text.PlainText
                                // "Nothing stopped working" is only said when the comparison RAN; a failed one says it failed
                                text: win.susFailed && !win.susLoaded ? qsTr("The update record could not be read.")
                                      : win.susBroke === 0 && win.logDark ? qsTr("The system log could not be read, so it is not known whether anything broke.")
                                      : qsTr("Nothing stopped working in the last 14 days.")
                                color: FaceKit.instMuted
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tCaption
                            }
                        }
                    }
                    Panel {
                        Layout.fillHeight: true
                        Layout.preferredWidth: 1
                        Layout.preferredHeight: 1
                        kicker: qsTr("UPDATES IN THESE DAYS")
                        trailing: !win.relLoaded ? "" : win.relFailed ? win.older("rel") : win.relDark("updates") ? qsTr("not read") : qsTr("14 days")
                        pipKind: win.relFailed || win.relDark("updates") ? "amber" : win.relLoaded ? "ice" : "off"
                        Item {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            ListView {
                                id: chUps
                                anchors.fill: parent
                                clip: true
                                boundsBehavior: Flickable.StopAtBounds
                                model: win.relUpdates
                                delegate: EventLine {
                                    required property var modelData
                                    width: chUps.width - Theme.s3
                                    ev: modelData
                                    onClicked: function (m) { win.evOpen(modelData); }
                                    onMenu: win.evMenu(modelData)
                                }
                            }
                            ScrollRail { flick: chUps; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom }
                            Empty {
                                visible: win.relUpdates.length === 0
                                text: !win.relLoaded && !win.relFailed ? qsTr("Reading the last two weeks…") : !win.relLoaded || win.relDark("updates") ? qsTr("The package log could not be read, so no update can be shown.") : qsTr("Nothing was updated in the last 14 days.")
                            }
                        }
                    }
                    Panel {
                        visible: win.setRows.length > 0
                        Layout.fillHeight: true
                        Layout.preferredWidth: 1
                        Layout.preferredHeight: 1
                        kicker: qsTr("SETTINGS")
                        trailing: SettingsStore.recording ? win.pl(win.setRows.length, qsTr("change"), qsTr("changes")) : qsTr("not kept")
                        pipKind: SettingsStore.recording ? "ice" : "off"
                        Item {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            ListView {
                                id: setList
                                objectName: "settingChanges"
                                anchors.fill: parent
                                clip: true
                                activeFocusOnTab: true
                                boundsBehavior: Flickable.StopAtBounds
                                model: win.setRows
                                property int sel: 0
                                currentIndex: sel
                                onCurrentIndexChanged: if (currentIndex >= 0) positionViewAtIndex(currentIndex, ListView.Contain)
                                Keys.onPressed: function (ev) {
                                    var n = win.setRows.length, r = win.setRows[setList.sel];
                                    if (ev.key === Qt.Key_Down) setList.sel = Math.min(n - 1, setList.sel + 1);
                                    else if (ev.key === Qt.Key_Up) setList.sel = Math.max(0, setList.sel - 1);
                                    else if (ev.key === Qt.Key_Home) setList.sel = 0;
                                    else if (ev.key === Qt.Key_End) setList.sel = n - 1;
                                    else if ((ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) && r && SettingsStore.isCurrent(r)) win.setAct(r);
                                    else if ((ev.modifiers & Qt.ControlModifier) && ev.key === Qt.Key_C && r) win.copyText(win.setText(r));
                                    else if ((ev.key === Qt.Key_Menu || (ev.key === Qt.Key_F10 && (ev.modifiers & Qt.ShiftModifier))) && r) win.setMenu(r);
                                    else return;
                                    ev.accepted = true;
                                }
                                delegate: Item {
                                    id: st
                                    required property var modelData
                                    required property int index
                                    readonly property bool current: SettingsStore.isCurrent(st.modelData)
                                    width: setList.width - Theme.s3
                                    height: stRow.implicitHeight + Theme.s3
                                    HoverHandler { id: stHov }
                                    TapHandler { id: stTap; onTapped: { setList.forceActiveFocus(); setList.sel = st.index; } }
                                    TapHandler { acceptedButtons: Qt.RightButton; onTapped: { setList.sel = st.index; win.setMenu(st.modelData); } }
                                    RoseFace {
                                        plain: true; asRow: true; on: setList.sel === st.index; pressed: stTap.pressed; hot: stHov.hovered; rowLit: setList.activeFocus ? 0.5 : 0.28
                                        anchors.fill: parent; radius: 5
                                        color: setList.sel === st.index ? FaceKit.instWashHot : (stHov.hovered ? FaceKit.instWash : "transparent")
                                    }
                                    RowLayout {
                                        id: stRow
                                        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; leftMargin: Theme.s3; rightMargin: Theme.s2 }
                                        spacing: Theme.s3
                                        ColumnLayout {
                                            Layout.fillWidth: true
                                            spacing: 1
                                            Text {
                                                renderType: Theme.textCrisp
                                                Layout.fillWidth: true
                                                textFormat: Text.PlainText
                                                text: win.setName(st.modelData.key) + ":  " + (st.modelData.hidden ? qsTr("changed (hidden)") : win.setValue(st.modelData.old) + " → " + win.setValue(st.modelData.new))
                                                color: Theme.swaTextValue
                                                font.family: Theme.fUi
                                                font.pixelSize: Theme.tLabel
                                                elide: Text.ElideRight
                                            }
                                            Text {
                                                renderType: Theme.textCrisp
                                                Layout.fillWidth: true
                                                textFormat: Text.PlainText
                                                text: (st.modelData.away ? qsTr("Before %1").arg(win.when(st.modelData.t)) : win.whenCap(st.modelData.t)) + " · " + win.setWho(st.modelData)
                                                color: FaceKit.instMuted
                                                font.family: Theme.fUi
                                                font.pixelSize: Theme.tCaption
                                                elide: Text.ElideRight
                                            }
                                        }
                                        IceBtn {
                                            visible: st.current
                                            text: SettingsStore.pageFor(st.modelData.key) !== "" ? qsTr("Open page") : qsTr("Undo")
                                            onTapped: win.setAct(st.modelData)
                                        }
                                    }
                                }
                            }
                            ScrollRail { flick: setList; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom }
                            Text {
                                renderType: Theme.textCrisp
                                anchors.centerIn: parent
                                width: parent.width - Theme.s6
                                horizontalAlignment: Text.AlignHCenter
                                wrapMode: Text.WordWrap
                                visible: win.setRows.length === 0
                                textFormat: Text.PlainText
                                text: SettingsStore.recording ? qsTr("No setting has been changed since this list began.") : qsTr("Changes to settings are not written down.")
                                color: FaceKit.instMuted
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tCaption
                            }
                        }
                    }
                }
            } }

            // ── RELIABILITY: fourteen days, what happened on each ─────────
            Late { place: 6; want: win.tab === "Reliability"; anchors.fill: parent; sourceComponent: ColumnLayout {
                id: rePg
                Connections { target: win; function onKeysToPage(page) { if (page === "Reliability") evList.forceActiveFocus(); } }
                anchors.fill: parent
                visible: win.tab === "Reliability"
                spacing: Theme.s4
                readonly property bool tall: rePg.height > rePg.width * 1.2
                readonly property var day: win.relDay.length ? (win.rel.days || []).filter(function (d) { return d.day === win.relDay; })[0] || null : win.today
                PageHead {
                    title: qsTr("Reliability")
                    // a blind read never scores: a day whose records could not be read has no score, and the line names what is missing
                    line: win.relFailed && !win.relLoaded ? qsTr("The record could not be read.")
                          : !win.relLoaded ? qsTr("Reading the last two weeks…")
                          : (win.today ? (win.scoreOf(win.today) >= 0 ? qsTr("Today %1 / 10").arg(win.today.score) : qsTr("Today not scored")) : qsTr("No record"))
                            + (win.relDark("crashes") ? "" : qsTr(" · %1 in 14 days").arg(win.pl(win.relCrashes, qsTr("crash"), qsTr("crashes"))))
                            + ((win.rel.failed_units || []).length ? qsTr(" · %1").arg(win.pl(win.rel.failed_units.length, qsTr("service failed"), qsTr("services failed"))) : "")
                            + (win.relBlind.length ? qsTr(" · could not read: %1").arg(win.relBlindText) : "")
                            + (win.rel.journal_persistent === false ? qsTr(" · the log is not kept across restarts") : "")
                            + (win.relFailed ? " · " + win.older("rel") : "")
                    IceBtn { visible: win.relDay.length > 0; text: qsTr("All 14 days"); onTapped: win.relDay = "" }
                    IceBtn { text: qsTr("Day's error log"); onTapped: win.showJournal(win.relDay.length ? win.relDay : (win.today ? win.today.day : "")) }
                    IceBtn { text: relProc.running ? qsTr("Reading…") : qsTr("Read again"); busy: relProc.running; onTapped: win.kick(relProc) }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.round(win.cardH(rePg.height) * 1.25)
                    Layout.maximumHeight: Math.round(win.cardH(rePg.height) * 1.25)
                    spacing: Theme.s4
                    Card {
                        Layout.preferredWidth: 2
                        kicker: qsTr("STABILITY · 14 DAYS")
                        trailing: win.relDay.length ? Qt.formatDate(new Date(win.relDay + "T12:00:00"), "dddd d MMMM") : win.scoreOf(win.today) >= 0 ? qsTr("tap a day") : ""
                        pipKind: win.relFailed || win.logDark ? "amber" : win.relLoaded ? (win.relCrashes > 0 ? "amber" : "ice") : "off"
                        DayBars {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            onDayTapped: function (day) { win.relDay = win.relDay === day ? "" : day; evList.forceActiveFocus(); }
                            Empty { visible: win.logDark; text: qsTr("The system log could not be read, so no day has a score.") }
                        }
                    }
                    Card {
                        kicker: win.relDay.length ? qsTr("THAT DAY") : qsTr("TODAY AND 14 DAYS")
                        pipKind: win.relFailed || win.relBlind.length ? "amber" : win.relLoaded ? "ice" : "off"
                        Reading {
                            text: !win.relLoaded ? (win.relFailed ? qsTr("Not read") : "…") : win.scoreOf(rePg.day) >= 0 ? qsTr("%1 / 10").arg(rePg.day.score) : qsTr("Not scored")
                            line: !win.relLoaded ? win.relError : win.relDay.length || win.scoreOf(rePg.day) < 0 ? "" : qsTr("Today, so far")
                        }
                        // a zero is only shown once that record was READ: before, and when its source failed, it is "—" / "not read"
                        Rows {
                            lines: { var c = function (k, v) { return win.cell("rel", win.relDark(k) ? qsTr("not read") : v); }; return [
                                win.row(qsTr("Programs that stopped"), c("crashes", win.relSum.crashes), win.relSum.crashes > 0),
                                win.row(qsTr("Kernel faults"), c("kernel", win.relSum.kernel), win.relSum.kernel > 0),
                                win.row(qsTr("Error messages"), c("errors", win.num(win.relSum.errors))),
                                win.row(qsTr("Days with updates"), c("updates", win.relSum.updates)),
                                win.row(qsTr("Services that failed"), c("units", (win.rel.failed_units || []).length), (win.rel.failed_units || []).length > 0)]; }
                        }
                    }
                }
                GridLayout {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    columns: rePg.tall ? 1 : 2
                    columnSpacing: Theme.s4
                    rowSpacing: Theme.s4
                    Panel {
                        Layout.fillHeight: true
                        Layout.preferredWidth: 2
                        Layout.preferredHeight: rePg.tall ? 2 : -1
                        kicker: win.relDay.length ? qsTr("WHAT HAPPENED THAT DAY") : qsTr("WHAT HAPPENED")
                        trailing: !win.relLoaded ? "" : win.relFailed ? win.older("rel") : win.relRows.length === 0 && win.relBlind.length ? qsTr("not read") : win.pl(win.relRows.length, qsTr("event"), qsTr("events"))
                        pipKind: win.relFailed || win.relBlind.length ? "amber" : win.relLoaded ? "ice" : "off"
                        Item {
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            ListView {
                                id: evList
                                anchors.fill: parent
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
                                delegate: EventLine {
                                    required property var modelData
                                    required property int index
                                    width: evList.width - Theme.s3
                                    ev: modelData
                                    selected: evList.sel === index
                                    onClicked: function (m) { evList.forceActiveFocus(); evList.sel = index; }
                                    onDoubleClicked: win.evOpen(modelData)
                                    onMenu: { evList.sel = index; win.evMenu(modelData); }
                                }
                            }
                            ScrollRail { flick: evList; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom }
                            Empty {
                                visible: (win.relLoaded || win.relFailed) && win.relRows.length === 0
                                text: !win.relLoaded ? qsTr("The record could not be read.") : win.relBlind.length ? qsTr("Nothing to show. Not read: %1.").arg(win.relBlindText)
                                      : win.relDay.length ? qsTr("Nothing was recorded that day.") : qsTr("Nothing recorded in the last 14 days.")
                            }
                        }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredWidth: 1
                        Layout.preferredHeight: rePg.tall ? 1 : -1
                        spacing: Theme.s4
                        Card {
                            id: stoppedCard
                            Layout.fillHeight: false
                            Layout.preferredHeight: stoppedCard.chrome + stoppedRead.implicitHeight + (stoppedRows.lines.length ? Theme.s3 + 20 * Math.min(6, stoppedRows.lines.length) : 0)
                            kicker: qsTr("STOPPED MOST OFTEN")
                            pipKind: !win.relLoaded ? "off" : win.relDark("crashes") || win.crashers.length > 0 ? "amber" : "ice"
                            Reading {
                                id: stoppedRead
                                text: !win.relLoaded ? (win.relFailed ? qsTr("Not read") : "…") : win.relDark("crashes") ? qsTr("Not read") : win.crashers.length ? win.crashers[0].name : qsTr("Nothing")
                                line: !win.relLoaded || win.relDark("crashes") ? "" : win.crashers.length ? qsTr("Last %1").arg(win.when(win.crashers[0].last)) : qsTr("No program stopped in 14 days")
                            }
                            Rows {
                                id: stoppedRows
                                visible: stoppedRows.lines.length > 0
                                lines: (win.relDark("crashes") ? [] : win.crashers.map(function (x) { return win.row(x.name, win.pl(x.count, qsTr("time"), qsTr("times")), true); }))
                                       .concat(win.relDark("units") ? [] : (win.rel.failed_units || []).map(function (u) { return win.row(String(u.unit || u), qsTr("failed"), true); }))
                            }
                        }
                        Card {
                            kicker: qsTr("DAY BY DAY")
                            trailing: win.relFailed && win.relLoaded ? win.older("rel") : ""
                            pipKind: win.relFailed || win.logDark ? "amber" : win.relLoaded ? "ice" : "off"
                            RowList { lines: win.dayRows; note: !win.relLoaded ? (win.relFailed ? qsTr("The record could not be read.") : qsTr("Reading the last two weeks…")) : "" }
                        }
                    }
                }
            } }

            // ── SECURITY: the posture, and what is listening ──────────────
            Late { place: 7; want: win.tab === "Security"; anchors.fill: parent; sourceComponent: ColumnLayout {
                id: sePg
                Connections { target: win; function onKeysToPage(page) { if (page === "Security") secList.forceActiveFocus(); } }
                anchors.fill: parent
                visible: win.tab === "Security"
                spacing: Theme.s4
                PageHead {
                    title: qsTr("Security")
                    // WORST-CLASS rule (T-0246): a failed read NEVER reads as "Every protection is on" or "0 open".
                    // It says it failed, with the reason, and Read again is the retry.
                    line: win.secFailed && !win.secLoaded ? qsTr("The security checks could not be run.")
                          : !win.secLoaded ? qsTr("Reading the protections…")
                          : (win.secOpen === 0 ? qsTr("Every protection that can be on is on") : [win.secOpen > win.secUnread ? win.pl(win.secOpen - win.secUnread, qsTr("thing to look at"), qsTr("things to look at")) : "", win.secUnread > 0 ? qsTr("%1 not read").arg(win.secUnread) : ""].filter(function (x) { return x !== ""; }).join(" · "))
                            + (win.portsDark ? qsTr(" · the listening ports could not be read") : qsTr(" · %1 open to the network").arg(win.pl(win.netPorts.length, qsTr("port"), qsTr("ports"))))
                            + (win.secFailed ? " · " + win.older("sec") : "")
                    IceBtn { text: secProc.running ? qsTr("Reading…") : qsTr("Read again"); busy: secProc.running; onTapped: win.kick(secProc) }
                    IceBtn { text: qsTr("Firewall"); onTapped: win.settings("firewall") }
                    IceBtn { text: qsTr("Security settings"); primary: win.secOpen > 0; onTapped: win.settings("security") }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.preferredHeight: win.cardH(sePg.height)
                    Layout.maximumHeight: win.cardH(sePg.height)
                    spacing: Theme.s4
                    Card {
                        kicker: qsTr("PROTECTIONS")
                        pipKind: win.secFailed ? "amber" : !win.secLoaded ? "off" : win.secOpen > 0 ? "amber" : "ice"
                        Reading { text: win.boards[5].reading; line: win.boards[5].detail; lines: 4 }
                        Rows {
                            lines: [win.row(qsTr("On or fine"), win.cell("sec", win.secRows.filter(function (i) { return i.level === 0; }).length)), win.row(qsTr("To look at"), win.cell("sec", win.secOpen - win.secUnread), win.secOpen > win.secUnread),
                                    win.row(qsTr("Not read"), win.cell("sec", win.secUnread), win.secUnread > 0)]
                        }
                    }
                    Card {
                        kicker: qsTr("OPEN TO THE NETWORK")
                        trailing: win.secFailed && win.secLoaded ? win.older("sec") : ""
                        pipKind: !win.secLoaded ? "off" : win.portsDark || win.secFailed || win.netPorts.length > 0 ? "amber" : "ice"
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Theme.s3
                            Reading {
                                // a number of ports is only said when `ss` ANSWERED; a failed read says it failed
                                text: !win.secLoaded ? (win.secFailed ? qsTr("Not read") : "…") : win.portsDark ? qsTr("Not read") : win.netPorts.length === 0 ? qsTr("0 ports") : win.pl(win.netPorts.length, qsTr("port"), qsTr("ports"))
                            }
                            IceBtn { visible: win.netPorts.length > 0; text: qsTr("Copy"); onTapped: win.copySay(win.netPorts.map(function (p) { return String(p.proto).toUpperCase() + " " + p.addr + ":" + p.port; }).join("\n"), qsTr("Port list copied")) }
                        }
                        RowList { visible: win.netPorts.length > 0; lines: win.netPorts.map(function (p) { return win.row(String(p.proto).toUpperCase() + "  " + p.port, p.addr); }) }
                        Text {
                            renderType: Theme.textCrisp
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            visible: win.netPorts.length === 0
                            textFormat: Text.PlainText
                            text: !win.secLoaded ? "" : win.portsDark ? qsTr("The listening ports could not be read: %1").arg(win.plainWhy(win.sec.ports_error, "sec")) : qsTr("Nothing is open to the network.")
                            color: FaceKit.instDim
                            font.family: Theme.fUi
                            font.pixelSize: Theme.instTCap
                            wrapMode: Text.WordWrap
                        }
                    }
                    Card {
                        kicker: qsTr("THIS COMPUTER ONLY")
                        trailing: win.secFailed && win.secLoaded ? win.older("sec") : ""
                        pipKind: !win.secLoaded ? "off" : win.portsDark || win.secFailed  ? "amber" : "ice"
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Theme.s3
                            Reading {
                                // a number of ports is only said when `ss` ANSWERED; a failed read says it failed
                                text: !win.secLoaded ? (win.secFailed ? qsTr("Not read") : "…") : win.portsDark ? qsTr("Not read") : win.localPorts.length === 0 ? qsTr("0 ports") : win.pl(win.localPorts.length, qsTr("port"), qsTr("ports"))
                            }
                            IceBtn { visible: win.localPorts.length > 0; text: qsTr("Copy"); onTapped: win.copySay(win.localPorts.map(function (p) { return String(p.proto).toUpperCase() + " " + p.addr + ":" + p.port; }).join("\n"), qsTr("Port list copied")) }
                        }
                        RowList { visible: win.localPorts.length > 0; lines: win.localPorts.map(function (p) { return win.row(String(p.proto).toUpperCase() + "  " + p.port, p.addr); }) }
                        Text {
                            renderType: Theme.textCrisp
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            visible: win.localPorts.length === 0
                            textFormat: Text.PlainText
                            text: !win.secLoaded ? "" : win.portsDark ? qsTr("The listening ports could not be read: %1").arg(win.plainWhy(win.sec.ports_error, "sec")) : qsTr("Nothing is listening on this computer only.")
                            color: FaceKit.instDim
                            font.family: Theme.fUi
                            font.pixelSize: Theme.instTCap
                            wrapMode: Text.WordWrap
                        }
                    }
                }
                Panel {
                    Layout.fillHeight: true
                    kicker: qsTr("EACH ONE")
                    trailing: win.secFailed && win.secLoaded ? win.older("sec") : win.secRows.length ? qsTr("the ones to look at first") : ""
                    pipKind: win.secFailed ? "amber" : !win.secLoaded ? "off" : win.secOpen > 0 ? "amber" : "ice"
                    Item {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        GridView {
                            id: secList
                            anchors.fill: parent
                            clip: true
                            activeFocusOnTab: true
                            keyNavigationEnabled: false
                            boundsBehavior: Flickable.StopAtBounds
                            readonly property int cols: secList.width >= 1200 ? 3 : secList.width >= 600 ? 2 : 1
                            readonly property int lines: Math.ceil(win.secRows.length / secList.cols)
                            cellWidth: Math.floor((secList.width - Theme.s3) / secList.cols)
                            // the rows share the height there is, between a line of text and a card's worth
                            cellHeight: Math.max(48, Math.min(72, Math.floor(secList.height / Math.max(1, secList.lines))))
                            model: win.secRows
                            property int sel: 0
                            function go(i) { secList.sel = Math.max(0, Math.min(win.secRows.length - 1, i)); secList.positionViewAtIndex(secList.sel, GridView.Contain); }
                            Keys.onPressed: function (ev) {
                                var n = win.secRows.length, r = win.secRows[secList.sel];
                                if (ev.key === Qt.Key_Down) secList.go(secList.sel + secList.cols);
                                else if (ev.key === Qt.Key_Up) secList.go(secList.sel - secList.cols);
                                else if (ev.key === Qt.Key_Right) secList.go(secList.sel + 1);
                                else if (ev.key === Qt.Key_Left) secList.go(secList.sel - 1);
                                else if (ev.key === Qt.Key_Home) secList.go(0);
                                else if (ev.key === Qt.Key_End) secList.go(n - 1);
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
                                width: secList.cellWidth - Theme.s2
                                height: secList.cellHeight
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
                                    y: srCol.y + 1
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
                                    anchors.verticalCenter: parent.verticalCenter
                                    spacing: 1
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: Theme.s3
                                        Text {
                                            renderType: Theme.textCrisp
                                            Layout.fillWidth: true
                                            elide: Text.ElideRight
                                            textFormat: Text.PlainText
                                            text: String(srow.modelData.label || "")
                                            color: Theme.swaTextValue
                                            font.family: Theme.fUi
                                            font.pixelSize: Theme.tLabel
                                            font.weight: srow.modelData.level >= 1 ? Theme.wStrong : Font.Normal
                                        }
                                        Text {
                                            renderType: Theme.textCrisp
                                            textFormat: Text.PlainText
                                            text: win.secState(srow.modelData)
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
                                        textFormat: Text.PlainText
                                        text: win.secDetail(srow.modelData)
                                        color: FaceKit.instMuted
                                        font.family: Theme.fUi
                                        font.pixelSize: Theme.tCaption
                                        wrapMode: Text.Wrap
                                        maximumLineCount: 2
                                        elide: Text.ElideRight
                                    }
                                }
                            }
                        }
                        ScrollRail { flick: secList; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom }
                        // the failed face: never a green board over a read that did not happen
                        ColumnLayout {
                            anchors.centerIn: parent
                            width: parent.width - Theme.s8 * 2
                            visible: win.secFailed && win.secRows.length === 0
                            spacing: Theme.s3
                            Text {
                                renderType: Theme.textCrisp
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                textFormat: Text.PlainText
                                text: qsTr("The security checks could not be run.")
                                color: Theme.swaTextValue
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tLabel
                                font.weight: Theme.wStrong
                                wrapMode: Text.WordWrap
                            }
                            IceBtn {
                                Layout.alignment: Qt.AlignHCenter
                                primary: true
                                text: secProc.running ? qsTr("Reading…") : qsTr("Try again")
                                busy: secProc.running
                                onTapped: win.kick(secProc)
                            }
                        }
                    }
                }
            } }
        }
    }

    // T-0304: A PAGE IS BUILT WHEN IT IS LOOKED AT, OR AFTER THE WINDOW. The Overview stands with the window; the seven others and the detail
    // sheet come in once it is there.
    QtObject {
        id: latePace
        property int up: 0
        property bool all: false
        readonly property var host: win
        readonly property int to: 8
        readonly property int rank: 9
        property Loader coming: null                // one at a time: several at once would hold the shell still
        readonly property bool busy: latePace.coming !== null && latePace.coming.status === Loader.Loading
        Component.onCompleted: AppPolicy.fill(latePace)
    }
    component Late: Loader {
        id: late
        property int place: 0                       // 0: only when it is asked for
        property bool want: false
        property bool asked: false                  // looked at once: it stays
        property bool up: false                     // turns true only when the part is there to see it, so a sheet opens as it always did
        readonly property int seedPass: 1           // MbPool: the part stands where this Loader stands
        asynchronous: !late.want && !late.asked     // nobody waits for it: a little per frame; asked for: now
        active: late.asked || (late.place > 0 && latePace.up >= late.place)
        onStatusChanged: if (late.status === Loader.Loading) latePace.coming = late
        onLoaded: late.up = late.want
        onWantChanged: { if (late.want) late.asked = true; late.up = late.want && late.item !== null; }
        Component.onCompleted: if (late.want) late.asked = true
        function now() { late.asked = true; }       // whoever calls this can use the part in the next line
    }

    // ── the detail sheet: a crash record, a day's errors, a held file ──────
    Late { place: 8; want: win.sheetOpen; anchors.fill: parent; z: 80; sourceComponent: Item {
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
                        textFormat: Text.PlainText
                        text: win.sheetTitle
                        color: Theme.swaTextValue
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tLabel
                        font.weight: Theme.wStrong
                        elide: Text.ElideRight
                    }
                    IceBtn { text: qsTr("Copy all"); onTapped: win.copySay(win.sheetLines.join("\n"), qsTr("Copied")) }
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
    } }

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
    // systemd's words for a timer's next run ("Sat 2026-12-26 03:10:00 EST")
    function nextRun(s) {
        var m = String(s || "").match(/(\d{4}-\d{2}-\d{2}) (\d{2}:\d{2})/);
        return m ? win.clock(m[1] + "T" + m[2] + ":00") : "—";
    }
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
    readonly property var lastTx: win.histRows.length ? win.histRows[0] : null
    readonly property var lastTxRows: {
        var t = win.lastTx || {}, tag = function (a, what) { return (a || []).map(function (p) { return { name: p.name, ver: p.ver, what: what }; }); };
        return tag(t.upgraded, "").concat(tag(t.installed, qsTr("added")), tag(t.downgraded, qsTr("put back")), tag(t.removed, qsTr("removed")));
    }
    readonly property var oftenRows: {
        var by = {};
        win.histRows.forEach(function (t) { (t.upgraded || []).forEach(function (p) { by[p.name] = (by[p.name] || 0) + 1; }); });
        return Object.keys(by).sort(function (a, b) { return by[b] - by[a] || a.localeCompare(b); }).map(function (k) { return win.row(k, win.pl(by[k], qsTr("time"), qsTr("times"))); });
    }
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
    function checkName(c) { var t = String(c.name || ""); return /\.\w+$/.test(t) ? t : win.capital(t); }
    function checkWord(c) { var r = win.checkRank(c); return r === 0 ? qsTr("failing") : r === 1 ? qsTr("to look at") : qsTr("fine"); }
    readonly property var checksByRank: win.checks.slice().sort(function (x, y) { return win.checkRank(x) - win.checkRank(y); })
    readonly property var healthRows: {
        var a = win.checksByRank;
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

    readonly property var bkTargets: win.bkStatus && win.bkStatus.targets instanceof Array ? win.bkStatus.targets : []
    // the tool answers "not enabled" also when systemd gave it no answer, so this never says "off"
    readonly property bool bkTimerOn: !!win.bkStatus && !!win.bkStatus.schedule && win.bkStatus.schedule.enabled === true
    readonly property string bkTimer: !win.bkStatus ? "—" : win.bkTimerOn ? qsTr("on") : qsTr("no timer seen")
    // the tool's own count, a row for each day that had a run; null = this version of the tool does not count days
    readonly property var bkDays: win.bkStatus && win.bkStatus.days instanceof Array ? win.bkStatus.days : null
    readonly property var bkCols: {
        if (!win.bkRuns.length) return [];
        var by = {};
        if (win.bkDays) win.bkDays.forEach(function (d) { by[d.day] = d; });
        else win.bkRuns.forEach(function (r) {
            var k = Qt.formatDate(new Date(String(r.when)), "yyyy-MM-dd"), d = by[k] || (by[k] = { bytes: 0, failed: 0, done: 0 });
            d.bytes += Number(r.bytes) || 0;
            if (r.ok) d.done++; else d.failed++;
        });
        var peak = Object.keys(by).reduce(function (m, k) { return Math.max(m, Number(by[k].bytes) || 0); }, 1);
        return win.lastDays().map(function (k) {
            var d = by[k], name = Qt.formatDate(new Date(k + "T12:00:00"), "ddd d MMM");
            return !d ? { day: k, h: -1, hot: false, dim: false, mark: false, tip: name + " · " + (win.bkDays ? qsTr("no run") : qsTr("no run on record")) }
                      : { day: k, h: d.failed > 0 && !d.bytes ? 0.08 : (Number(d.bytes) || 0) / peak, hot: d.failed > 0, dim: !d.failed, mark: false, tip: name + " · " + win.bytes(d.bytes) + (d.failed > 0 ? qsTr(" · failed") : "") };
        });
    }
    readonly property string snapWords: win.snaps.length ? (win.snapsDark ? qsTr("%1, some not read").arg(win.snaps.length) : String(win.snaps.length))
                                      : win.snapsDark ? qsTr("not read") : win.bk.snapper_missing ? qsTr("not listed") : qsTr("none")
    readonly property string snapNewest: win.snaps.reduce(function (m, s) { return String(s.date || "") > m ? String(s.date) : m; }, "")

    // Overview queue
    // Enter, the menu key and Ctrl+C work on the thing the queue points at; -1 is the first thing, which the stage shows
    function needKey(ev) {
        var at = win.needs[needList.sel + 1];
        if (ev.key === Qt.Key_Down) needList.sel = Math.min(win.needs.length - 2, needList.sel + 1);
        else if (ev.key === Qt.Key_Up) needList.sel = Math.max(-1, needList.sel - 1);
        else if ((ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) && at) win.tab = at.go;
        else if ((ev.key === Qt.Key_Menu || (ev.key === Qt.Key_F10 && (ev.modifiers & Qt.ShiftModifier))) && at) win.needMenu(at);
        else if ((ev.modifiers & Qt.ControlModifier) && ev.key === Qt.Key_C && at) win.copyText(at.title + " — " + at.sub);
        else return;
        if (needList.sel >= 0) needList.positionViewAtIndex(needList.sel, ListView.Contain);
        ev.accepted = true;
    }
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
    readonly property bool defsDark: win.defs.present === undefined || (!win.defs.present && !!win.prot.defs_error)
    readonly property string defAgeCap: win.capital(win.defAge)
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
        if (k === "scan-skipped") return qsTr("Scan skipped");
        if (k === "scan-error") return qsTr("Scan failed");
        return win.capital(k.replace(/-/g, " "));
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
    readonly property var relUpdates: (win.rel.events || []).filter(function (e) { return e.kind === "update"; })
    readonly property var dayRows: (win.rel.days || []).slice().reverse().map(function (d) {
        var n = win.scoreOf(d), what = d.crashes > 0 ? win.pl(d.crashes, qsTr("crash"), qsTr("crashes")) : win.pl(win.num(d.errors), qsTr("error"), qsTr("errors"));
        return win.row(Qt.formatDate(new Date(d.day + "T12:00:00"), "ddd d MMM"), n < 0 ? qsTr("not scored") : n + " · " + what, d.crashes > 0);
    })
    readonly property int susBroke: (win.sus.problems || []).length + (win.sus.quiet || []).length
    // the programs that stopped in the 14 days, the most often first
    readonly property var crashers: {
        var by = {}, ev = win.rel.events || [];
        for (var i = 0; i < ev.length; i++) {
            if (ev[i].kind !== "crash") continue;
            var x = String(ev[i].exe || "?");
            if (!by[x]) by[x] = { exe: x, name: win.baseName(x), count: 0, last: String(ev[i].t) };
            by[x].count++;
            if (String(ev[i].t) > by[x].last) by[x].last = String(ev[i].t);
        }
        return Object.keys(by).map(function (k) { return by[k]; }).sort(function (a, b) { return b.count - a.count || String(b.last).localeCompare(a.last); });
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
        if (win.scoreOf(d) < 0)
            return Qt.formatDate(new Date(d.day + "T12:00:00"), "ddd d MMM") + " · " + qsTr("not scored, the log was not read");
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
    readonly property bool portsDark: win.sec.ports_error !== undefined
    readonly property var secRows: (win.sec.items || []).slice().sort(function (x, y) { return (y.level >= 1 ? 1 : 0) - (x.level >= 1 ? 1 : 0); })
    readonly property var netPorts: (win.sec.ports || []).filter(function (p) { return !p.local_only; })
    readonly property var localPorts: (win.sec.ports || []).filter(function (p) { return !!p.local_only; })
    function secText(i) { return String(i.label || "") + ": " + win.secState(i) + (i.detail ? "\n" + win.secDetail(i) : ""); }
    function secMenu(i) {
        var rows = [];
        if (i.settings)
            rows.push({ label: qsTr("Open in Settings"), icon: "lock", action: function () { win.settings(i.settings); } });
        rows.push({ label: qsTr("Copy"), icon: "clip", action: function () { win.copyText(win.secText(i)); } });
        Menu.openAtPointer(rows, null, String(i.label || qsTr("Security")), 0, 0);
    }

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
