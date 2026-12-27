pragma ComponentBehavior: Bound
// Nyxus Suxyn — the restore-point browser (bak-restore-ui, 2026-12-05). Lives in Settings > Recovery.
//
// Like Windows "Previous versions" and macOS Time Machine: every restore point of the system files and of the
// home folders, newest first (filter by kind, by place, by words); open one to walk its folders READ-ONLY and
// see, item by item, whether it is the same, changed or gone on the computer now; bring back one file or
// folder (or several) — beside the current one ("keep both"), over it (the current one is kept, so Undo puts
// it back), or into a folder you choose; and, for the system, start the full restore of that point (the page's
// own nyxus-undo flow, restart needed).
//
// Where the work happens (none of it here is root):
//   · reading + home restores   snapshots-io.py list / ls / info / restore / restores / restore-undo / pick-folder
//   · system file back in place pkexec nyxus-recovery-helper restore-root NUM REL keep-both|replace (+ -undo ID)
//   · home restore points       pkexec nyxus-recovery-helper home-browse on (once: read-only access for this account)
// Keyboard: arrows move, Enter opens, Space marks, Backspace / Alt+Left goes up a folder, Escape goes back,
// Ctrl+A marks all, Ctrl+Z undoes the last restore, the Menu key (or Shift+F10) opens the row's menu. Mouse: click, Ctrl+click marks,
// double-click opens, right-click opens the menu.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

Item {
    id: br
    property real tone: 0.35
    signal systemRestore(int num)          // the page runs its preview → apply → restart flow

    readonly property string io: decodeURIComponent(String(Qt.resolvedUrl("snapshots-io.py")).replace(/^file:\/\//, ""))
    readonly property string setIo: decodeURIComponent(String(Qt.resolvedUrl("settings-io.py")).replace(/^file:\/\//, ""))
    readonly property string rootPath: "PATH=/usr/local/sbin:/usr/local/bin:/usr/bin"
    readonly property string helper: "/usr/local/libexec/nyxus-recovery-helper"

    Layout.fillWidth: true
    implicitHeight: col.implicitHeight + 2 * Theme.s6
    clip: true

    // ── the list ────────────────────────────────────────────────────────────────────────────────
    property var points: []
    property var access: ({})
    property var yesterday: ({})
    property string homeRel: ""
    property int latest: 0
    property bool listRead: false
    property string listError: ""
    property string fCfg: "all"           // all | root | home
    property string fKind: "any"          // any | auto | update | manual
    property string query: ""
    property int cur: 0                   // keyboard row in the list
    readonly property var shown: {
        var q = br.query.trim().toLowerCase(), out = [];
        for (var i = 0; i < br.points.length; ++i) {
            var p = br.points[i];
            if (br.fCfg !== "all" && p.config !== br.fCfg) continue;
            if (br.fKind === "auto" && p.kind !== "hourly" && p.kind !== "daily") continue;
            if (br.fKind === "update" && p.kind !== "update" && p.kind !== "before-update") continue;
            if (br.fKind === "manual" && p.kind !== "manual" && p.kind !== "before-change") continue;
            if (q !== "" && (br.whenText(p) + " " + p.label + " " + p.description + " " + br.placeText(p.config) + " #" + p.num)
                    .toLowerCase().indexOf(q) < 0) continue;
            out.push(p);
        }
        return out;
    }
    readonly property bool homeLocked: br.access.home === "locked"

    // ── one open restore point ───────────────────────────────────────────────────────────────────
    property string mode: "list"          // list | files
    property var openPt: null
    property string rel: ""
    property var entries: []
    property bool lsBusy: false
    property string lsNote: ""
    property bool truncated: false
    property string lsPath: ""            // this folder inside the restore point, as a real path (for Files)
    property bool inOwnHome: false
    property int fcur: 0
    property var marked: ({})             // name -> true
    readonly property var markedNames: {
        var a = [];
        for (var i = 0; i < br.entries.length; ++i)
            if (br.marked[br.entries[i].name] === true) a.push(br.entries[i].name);
        return a;
    }

    // ── restoring ───────────────────────────────────────────────────────────────────────────────
    property bool sheetOpen: false
    property var sheetNames: []
    property string sheetMode: "keep-both"   // keep-both | replace | to-folder
    property string sheetDest: ""
    property var sheetInfo: null
    property string sheetNote: ""
    property bool busy: false
    property var queue: []
    property var done: []                  // results of the run in progress
    property string resultText: ""
    property bool resultOk: true
    property var lastIds: []               // what Undo puts back
    property string lastFolder: ""
    property var restores: []

    function plural(n, one, many) { return Number(n) === 1 ? one : many.arg(n); }
    function human(n) {
        var v = Number(n) || 0, u = [qsTr("bytes"), "KB", "MB", "GB", "TB"], i = 0;
        while (v >= 1000 && i < u.length - 1) { v /= 1000; ++i; }
        return i === 0 ? qsTr("%1 bytes").arg(Math.round(v)) : (v < 10 ? v.toFixed(1) : Math.round(v)) + " " + u[i];
    }
    function whenText(p) {
        var d = new Date(String(p.date).replace(" ", "T"));
        return isNaN(d.getTime()) ? String(p.date) : Qt.formatDateTime(d, ("ddd d MMM yyyy, " + Prefs.timeFmt));
    }
    function placeText(c) { return c === "home" ? qsTr("Home folders") : qsTr("System files"); }
    function kindText(p) {
        return ({ "hourly": qsTr("Hourly"), "daily": qsTr("Daily"), "update": qsTr("Update"),
                  "before-update": qsTr("Before an update"), "manual": qsTr("Made by you"),
                  "before-change": qsTr("Before a change") })[p.kind] || p.label;
    }
    function kindGlyph(p) {
        return p.kind === "update" || p.kind === "before-update" ? "refresh" : p.kind === "manual" ? "plus"
             : p.kind === "before-change" ? "shield" : "clock";
    }
    function nowText(e) {
        return e.now === "gone" ? qsTr("Gone now") : e.now === "changed" ? qsTr("Changed since") : e.now === "same" ? qsTr("Same now") : "";
    }
    function mtimeText(t) { return t > 0 ? Qt.formatDateTime(new Date(t * 1000), ("d MMM yyyy, " + Prefs.timeFmt)) : ""; }
    function crumbs() {
        var a = [{ label: br.openPt && br.openPt.config === "home" ? qsTr("Home folders") : qsTr("System"), rel: "" }];
        if (br.rel === "") return a;
        var parts = br.rel.split("/"), acc = "";
        for (var i = 0; i < parts.length; ++i) {
            acc = acc === "" ? parts[i] : acc + "/" + parts[i];
            a.push({ label: parts[i], rel: acc });
        }
        return a;
    }
    function relOf(name) { return br.rel === "" ? name : br.rel + "/" + name; }
    function entryByName(n) {
        for (var i = 0; i < br.entries.length; ++i) if (br.entries[i].name === n) return br.entries[i];
        return null;
    }
    function pathSafe(r) { return /^[A-Za-z0-9._@+,=:~%#() \/-]+$/.test(r) && r.indexOf("/") > 0; }
    function exitWords(code) {
        if (code === 124 || code === 137) return qsTr("No answer in time. Nothing was changed.");
        if (code === 126 || code === 127) return qsTr("The password prompt was cancelled or refused, so nothing was changed.");
        return qsTr("It stopped (%1). Nothing was changed.").arg(code);
    }
    function helperWords(err, code) {
        var m = String(err || "").trim().split("\n").filter(function (l) { return l.indexOf("nyxus-recovery-helper: ") === 0; });
        if (m.length) { var t = m[m.length - 1].replace("nyxus-recovery-helper: ", ""); return t.charAt(0).toUpperCase() + t.slice(1) + "."; }
        return br.exitWords(code);
    }

    // ── loading ─────────────────────────────────────────────────────────────────────────────────
    function reload() { if (!listProc.running) listProc.running = true; restoresProc.running = true; }
    Component.onCompleted: br.reload()
    Process {
        id: listProc
        running: false
        command: ["python3", br.io, "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                var v = null;
                try { v = JSON.parse(String(this.text)); } catch (e) { v = null; }
                // T-0242 fault 17: a dead helper is not a read. listRead means one good list;
                // listError marks the newest read failed, and a stale list stays, said so.
                if (!v || !v.ok) { br.listError = qsTr("The restore points could not be read."); return; }
                br.listRead = true;
                br.listError = "";
                br.points = v.points || [];
                br.access = v.access || {};
                br.yesterday = v.yesterday || {};
                br.homeRel = String(v.homeRel || "");
                br.latest = v.latest || 0;
                br.cur = Math.min(br.cur, Math.max(0, br.shown.length - 1));
            }
        }
    }
    Process {
        id: restoresProc
        running: false
        command: ["python3", br.io, "restores"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { br.restores = JSON.parse(String(this.text)).restores || []; } catch (e) { br.restores = []; }
            }
        }
    }

    function openPoint(p, startRel) {
        if (!p) return;
        if (!p.open) {
            br.resultOk = false;
            br.resultText = p.config === "home" ? qsTr("Home folder restore points are locked. Allow browsing first (above).")
                                                : qsTr("This account may not open that restore point.");
            return;
        }
        br.openPt = p;
        br.mode = "files";
        var start = startRel !== undefined ? startRel : (p.config === "home" && br.homeRel !== "" ? br.homeRel : "");
        br.go(start);
    }
    // open a restore point by number (the page's "Restore yesterday" row)
    function openNum(config, num) {
        for (var i = 0; i < br.points.length; ++i)
            if (br.points[i].config === config && br.points[i].num === num) { br.openPoint(br.points[i]); return true; }
        return false;
    }
    function go(r) {
        br.rel = r;
        br.marked = ({});
        br.fcur = 0;
        br.lsBusy = true;
        br.lsNote = "";
        lsProc.command = ["python3", br.io, "ls", br.openPt.config, String(br.openPt.num), r];
        lsProc.running = true;
        Qt.callLater(function () { filesView.forceActiveFocus(); });
    }
    function up() {
        if (br.rel === "") { br.backToList(); return; }
        var i = br.rel.lastIndexOf("/");
        br.go(i < 0 ? "" : br.rel.slice(0, i));
    }
    function backToList() {
        br.mode = "list"; br.openPt = null; br.entries = []; br.sheetOpen = false;
        Qt.callLater(function () { listView.forceActiveFocus(); });
    }
    Process {
        id: lsProc
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                var v = null;
                try { v = JSON.parse(String(this.text)); } catch (e) { v = null; }
                br.lsBusy = false;
                if (!v || !v.ok) { br.entries = []; br.lsNote = v && v.error ? String(v.error) : qsTr("This folder could not be read."); return; }
                br.entries = v.entries || [];
                br.truncated = !!v.truncated;
                br.lsPath = String(v.path || "");
                br.inOwnHome = !!v.inOwnHome;
                br.lsNote = br.entries.length === 0 ? qsTr("This folder was empty at that time.") : "";
            }
        }
    }

    function toggleMark(n) {
        var m = {};
        for (var k in br.marked) m[k] = br.marked[k];
        m[n] = !m[n];
        br.marked = m;
    }
    function markAll() {
        var m = {}, all = br.markedNames.length < br.entries.length;
        if (all) for (var i = 0; i < br.entries.length; ++i) m[br.entries[i].name] = true;
        br.marked = m;
    }
    // the items an action is about: the marked ones, else the row the keyboard/mouse is on
    function targets() {
        if (br.markedNames.length > 0) return br.markedNames;
        var e = br.entries[br.fcur];
        return e ? [e.name] : [];
    }
    function activate(e) {
        if (!e) return;
        if (br.markedNames.length > 0 && br.marked[e.name] === true) { br.askRestore(br.markedNames); return; }
        if (e.kind === "dir" && e.readable) br.go(br.relOf(e.name));
        else if (e.kind === "dir") { br.resultOk = false; br.resultText = qsTr("Only an administrator can open this folder."); }
        else br.askRestore([e.name]);
    }

    // ── the sheet: how to bring it back ──────────────────────────────────────────────────────────
    readonly property bool canInPlace: br.openPt !== null && (br.openPt.config === "root" || br.inOwnHome)
    readonly property bool isSystem: br.openPt !== null && br.openPt.config === "root"
    function askRestore(names) {
        if (!names || names.length === 0) return;
        br.sheetNames = names;
        br.sheetInfo = null;
        br.sheetNote = "";
        br.sheetMode = br.canInPlace ? "keep-both" : "to-folder";
        if (br.sheetDest === "") br.sheetDest = Quickshell.env("HOME") || "";
        br.sheetOpen = true;
        if (names.length === 1) {
            infoProc.command = ["python3", br.io, "info", br.openPt.config, String(br.openPt.num), br.relOf(names[0])];
            infoProc.running = true;
        }
        Qt.callLater(function () { sheet.forceActiveFocus(); });
    }
    Process {
        id: infoProc
        running: false
        stdout: StdioCollector {
            onStreamFinished: { try { br.sheetInfo = JSON.parse(String(this.text)); } catch (e) { br.sheetInfo = null; } }
        }
    }
    function sheetTitle() {
        return br.sheetNames.length === 1 ? qsTr("Restore “%1”").arg(br.sheetNames[0])
                                           : qsTr("Restore %1 items").arg(br.sheetNames.length);
    }
    function sheetSub() {
        var s = br.openPt ? qsTr("From %1").arg(br.whenText(br.openPt)) : "";
        var i = br.sheetInfo;
        if (i && i.ok) s += " · " + (i.kind === "dir" ? br.plural(i.files, qsTr("1 file"), qsTr("%1 files")) + ", " : "")
                            + br.human(i.size) + (i.complete ? "" : "+");
        if (i && i.ok && i.now === "gone") s += " · " + qsTr("not on the computer now");
        return s;
    }
    onSheetModeChanged: if (br.sheetOpen && br.sheetMode === "to-folder") Qt.callLater(function () { destField.focusField(); })
    function pickFolder() {
        if (pickProc.running) return;
        pickProc.command = ["python3", br.io, "pick-folder", br.sheetDest];
        pickProc.running = true;
    }
    Process {
        id: pickProc
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                var v = null;
                try { v = JSON.parse(String(this.text)); } catch (e) { v = null; }
                if (v && v.ok) { br.sheetDest = String(v.path); br.sheetMode = "to-folder"; }
                else if (v && v.error) br.sheetNote = String(v.error);
            }
        }
    }
    function startRestore() {
        if (br.busy || br.sheetNames.length === 0) return;
        if (br.sheetMode === "to-folder" && br.sheetDest.trim() === "") { br.sheetNote = qsTr("Choose a folder first."); return; }
        if (br.isSystem && br.sheetMode !== "to-folder") {
            for (var i = 0; i < br.sheetNames.length; ++i)
                if (!br.pathSafe(br.relOf(br.sheetNames[i]))) {
                    br.sheetNote = qsTr("“%1” is put back in its place only through a folder of your choice: its name or place has characters the administrator tool does not accept.").arg(br.sheetNames[i]);
                    return;
                }
        }
        br.queue = br.sheetNames.slice(0);
        br.done = [];
        br.busy = true;
        br.sheetOpen = false;
        br.resultText = "";
        br.next();
    }
    function next() {
        if (br.queue.length === 0) { br.finish(); return; }
        var n = br.queue[0], r = br.relOf(n);
        br.queue = br.queue.slice(1);
        if (br.isSystem && br.sheetMode !== "to-folder") {
            sysProc.item = r;
            sysProc.command = ["env", br.rootPath, "timeout", "-k", "5", "600", "/usr/bin/pkexec", br.helper,
                               "restore-root", String(br.openPt.num), r, br.sheetMode];
            sysProc.running = true;
        } else {
            restoreProc.command = ["python3", br.io, "restore", br.openPt.config, String(br.openPt.num), r, br.sheetMode]
                                  .concat(br.sheetMode === "to-folder" ? [br.sheetDest.trim()] : []);
            restoreProc.running = true;
        }
    }
    Process {
        id: restoreProc
        running: false
        stdout: StdioCollector {
            onStreamFinished: {
                var v = null;
                try { v = JSON.parse(String(this.text)); } catch (e) { v = null; }
                br.done = br.done.concat([v || { ok: false, error: qsTr("The restore did not answer.") }]);
                if (v && !v.ok) br.queue = [];        // stop at the first failure and say it
                br.next();
            }
        }
    }
    Process {
        id: sysProc
        running: false
        property string item: ""
        property string outText: ""
        property string errText: ""
        onRunningChanged: if (running) { outText = ""; errText = ""; }
        stdout: StdioCollector { onStreamFinished: sysProc.outText = String(this.text) }
        stderr: StdioCollector { onStreamFinished: sysProc.errText = String(this.text) }
        onExited: function (code) {
            var v = null;
            try { var ls = sysProc.outText.trim().split("\n"); v = JSON.parse(ls[ls.length - 1]); } catch (e) { v = null; }
            if (code === 0 && v && v.ok) {
                br.done = br.done.concat([{ ok: true, sys: true, id: v.id, dest: v.dest, name: String(v.dest).replace(/^.*\//, ""), replaced: !!v.replaced }]);
                recordProc.command = ["python3", br.io, "record-system", String(v.id), "root", String(br.openPt.num), sysProc.item, br.sheetMode, String(v.dest)];
                recordProc.running = true;
            } else {
                br.done = br.done.concat([{ ok: false, error: br.helperWords(sysProc.errText, code) }]);
                br.queue = [];
                if (v && v.ok === false && v.partial && /^\d{8}-\d{6}-\d{1,9}$/.test(String(v.id))) {
                    // the helper kept a half-made copy: note it so Earlier restores can offer to remove it (HF4)
                    recordProc.command = ["python3", br.io, "record-system-failed", String(v.id), "root", String(br.openPt.num), sysProc.item, br.sheetMode];
                    recordProc.running = true;
                } else br.next();
            }
        }
    }
    Process {
        id: recordProc
        running: false
        onExited: br.next()
    }
    Timer { interval: 660000; running: sysProc.running; onTriggered: sysProc.running = false }

    function finish() {
        br.busy = false;
        var ok = br.done.filter(function (d) { return d.ok; }), bad = br.done.filter(function (d) { return !d.ok; });
        br.lastIds = ok.map(function (d) { return d.sys ? "sys-" + d.id + "|" + d.id : d.id; });
        br.lastFolder = ok.length ? String(ok[0].dest).replace(/\/[^\/]*$/, "") : "";
        br.resultOk = bad.length === 0;
        var t = "";
        if (ok.length === 1) t = qsTr("Restored as “%1”").arg(ok[0].name) + (ok[0].replaced ? " · " + qsTr("the current one is kept for Undo") : "");
        else if (ok.length > 1) t = qsTr("%1 items restored").arg(ok.length);
        if (bad.length) t = (t !== "" ? t + " · " : "") + String(bad[0].error);
        br.resultText = t;
        restoresProc.running = true;
        if (br.openPt) br.go(br.rel);
    }
    // Undo of the last run: home items by snapshots-io, system items by the helper (one password)
    property var undoQ: []
    property int undoOk: 0
    property string undoErr: ""
    function undoLast() { br.undoIds(br.lastIds); }
    function undoIds(ids) {
        if (undoProc.running || ids.length === 0) return;
        br.undoQ = ids.slice(0); br.undoOk = 0; br.undoErr = "";
        br.undoNext();
    }
    function undoNext() {
        if (br.undoQ.length === 0) {
            br.resultOk = br.undoErr === "";
            br.resultText = br.undoErr === "" ? qsTr("Undone · %1 put back the way it was").arg(br.plural(br.undoOk, qsTr("1 item"), qsTr("%1 items"))) : br.undoErr;
            br.lastIds = [];
            restoresProc.running = true;
            if (br.openPt) br.go(br.rel);
            return;
        }
        var id = br.undoQ[0];
        br.undoQ = br.undoQ.slice(1);
        if (id.indexOf("|") > 0) {
            undoProc.sysId = id.split("|")[0];
            undoProc.command = ["env", br.rootPath, "timeout", "-k", "5", "300", "/usr/bin/pkexec", br.helper, "restore-root-undo", id.split("|")[1]];
        } else {
            undoProc.sysId = "";
            undoProc.command = ["python3", br.io, "restore-undo", id];
        }
        undoProc.running = true;
    }
    Process {
        id: undoProc
        running: false
        property string sysId: ""
        property string outText: ""
        property string errText: ""
        onRunningChanged: if (running) { outText = ""; errText = ""; }
        stdout: StdioCollector { onStreamFinished: undoProc.outText = String(this.text) }
        stderr: StdioCollector { onStreamFinished: undoProc.errText = String(this.text) }
        onExited: function (code) {
            var v = null;
            try { var ls = undoProc.outText.trim().split("\n"); v = JSON.parse(ls[ls.length - 1]); } catch (e) { v = null; }
            if (code === 0 && v && v.ok) {
                br.undoOk += 1;
                if (undoProc.sysId !== "") { markProc.command = ["python3", br.io, "mark-system-undone", undoProc.sysId]; markProc.running = true; }
            } else {
                br.undoErr = undoProc.sysId !== "" ? br.helperWords(undoProc.errText, code) : (v && v.error ? String(v.error) : br.exitWords(code));
            }
            br.undoNext();
        }
    }
    Process { id: markProc; running: false }

    // a restore that did not finish: remove ONLY its half-made copy, when the person asks (HF4). Home items by
    // snapshots-io; system items by the helper (password), then the note is marked
    function cleanRec(r) {
        if (cleanProc.running || !r || !r.canClean) return;
        if (r.state === "system-failed") {
            cleanProc.sysId = String(r.id);
            cleanProc.command = ["env", br.rootPath, "timeout", "-k", "5", "300", "/usr/bin/pkexec", br.helper, "restore-root-clean", String(r.helperId)];
        } else {
            cleanProc.sysId = "";
            cleanProc.command = ["python3", br.io, "restore-clean", String(r.id)];
        }
        cleanProc.running = true;
    }
    Process {
        id: cleanProc
        running: false
        property string sysId: ""
        property string outText: ""
        property string errText: ""
        onRunningChanged: if (running) { outText = ""; errText = ""; }
        stdout: StdioCollector { onStreamFinished: cleanProc.outText = String(this.text) }
        stderr: StdioCollector { onStreamFinished: cleanProc.errText = String(this.text) }
        onExited: function (code) {
            var v = null;
            try { var ls = cleanProc.outText.trim().split("\n"); v = JSON.parse(ls[ls.length - 1]); } catch (e) { v = null; }
            br.resultOk = code === 0 && v !== null && v.ok === true;
            if (br.resultOk) {
                br.resultText = qsTr("The half-made copy was removed. Nothing else was touched.")
                                + (v.kept === true || (v.kept && v.kept !== "") ? " " + qsTr("The item that was there is still kept safe.") : "");
                if (cleanProc.sysId !== "") { markProc.command = ["python3", br.io, "restore-clean", cleanProc.sysId]; markProc.running = true; }
            } else {
                br.resultText = cleanProc.sysId !== "" ? br.helperWords(cleanProc.errText, code) : (v && v.error ? String(v.error) : br.exitWords(code));
            }
            restoresTimer.restart();
        }
    }
    Timer { id: restoresTimer; interval: 400; onTriggered: restoresProc.running = true }

    // home restore points: allow this account to open them (one password, kept)
    function unlockHome() {
        if (unlockProc.running) return;
        unlockProc.command = ["env", br.rootPath, "timeout", "-k", "5", "120", "/usr/bin/pkexec", br.helper, "home-browse", "on"];
        unlockProc.running = true;
    }
    Process {
        id: unlockProc
        running: false
        property string errText: ""
        onRunningChanged: if (running) errText = ""
        stderr: StdioCollector { onStreamFinished: unlockProc.errText = String(this.text) }
        onExited: function (code) {
            br.resultOk = code === 0;
            br.resultText = code === 0 ? qsTr("Home folder restore points can be opened now (read-only; each file keeps its own permissions).")
                                       : br.helperWords(unlockProc.errText, code);
            br.reload();
        }
    }
    Process { id: showProc; running: false }
    function showInFiles(folder) {
        if (folder === "") return;
        showProc.command = ["python3", br.setIo, "browse", folder];
        showProc.running = true;
    }

    // menus (right-click and the Menu key)
    function pointMenu(p) {
        var rows = [{ label: qsTr("Open"), icon: "folder", action: function () { br.openPoint(p); } }];
        if (p.config === "root")
            rows.push({ label: qsTr("Restore all system files to this point…"), icon: "refresh", action: function () { br.systemRestore(p.num); } });
        rows.push({ separator: true });
        rows.push({ label: qsTr("Copy its number (#%1)").arg(p.num), icon: "copy", action: function () { Run.copy(String(p.num), null, null); } });
        Menu.openAtPointer(rows, null, br.whenText(p), 0, 0);
    }
    function fileMenu(e) {
        var names = br.marked[e.name] === true ? br.markedNames : [e.name];
        var rows = [];
        if (e.kind === "dir" && e.readable) rows.push({ label: qsTr("Open"), icon: "folder", action: function () { br.go(br.relOf(e.name)); } });
        rows.push({ label: names.length > 1 ? qsTr("Restore %1 items…").arg(names.length) : qsTr("Restore…"), icon: "undo",
                    action: function () { br.askRestore(names); } });
        rows.push({ label: qsTr("Restore to a folder…"), icon: "folder",
                    action: function () { br.askRestore(names); br.sheetMode = "to-folder"; } });
        rows.push({ separator: true });
        rows.push({ label: br.marked[e.name] === true ? qsTr("Unmark") : qsTr("Mark"), icon: "check", hint: qsTr("Space"),
                    action: function () { br.toggleMark(e.name); } });
        rows.push({ label: qsTr("Copy path in the restore point"), icon: "copy",
                    action: function () { Run.copy("/" + br.relOf(e.name), null, null); } });
        Menu.openAtPointer(rows, null, e.name, 0, 0);
    }

    // the result of the last restore / undo: shown right above the list it is about (list or folder), so it is
    // seen where the work happened, not below the fold
    Component {
        id: resultComp
        RowLayout {
            spacing: Theme.s5
            SetGlyph { mx: Theme.mx; name: br.resultOk ? "check" : "warn"; size: 14; color: br.resultOk ? Theme.okMi : Theme.swWarn; Layout.alignment: Qt.AlignTop }
            Text { renderType: Theme.textCrisp; Layout.fillWidth: true; wrapMode: Text.WordWrap; textFormat: Text.PlainText; text: br.resultText
                   color: Theme.textValue; font.family: Theme.fUi; font.pixelSize: Theme.tLabel }
            SetButton { visible: br.lastIds.length > 0; text: qsTr("Undo"); icon: "undo"; small: true; tone: br.tone; busy: undoProc.running; busyText: qsTr("Undoing…"); keys: qsTr("Ctrl+Z")
                        Layout.alignment: Qt.AlignTop; onClicked: br.undoLast() }
            SetButton { visible: br.lastFolder !== ""; text: qsTr("Show in Files"); icon: "folder"; small: true; ghost: true; tone: br.tone
                        Layout.alignment: Qt.AlignTop; onClicked: br.showInFiles(br.lastFolder) }
            SetButton { text: qsTr("Close"); small: true; ghost: true; tone: br.tone; Layout.alignment: Qt.AlignTop
                        onClicked: { br.resultText = ""; br.lastIds = []; br.lastFolder = ""; } }
        }
    }

    // ═════════════════════════════════════════════════════════════════════════════════════════════
    ColumnLayout {
        id: col
        x: Theme.s6
        y: Theme.s6
        width: br.width - 2 * Theme.s6
        spacing: Theme.s4

        // home restore points locked: say so, and offer the one-time permission
        RowLayout {
            visible: br.listRead && br.homeLocked
            Layout.fillWidth: true
            spacing: Theme.s5
            SetGlyph { mx: Theme.mx; name: "lock"; size: 16; color: Theme.swBody; Layout.alignment: Qt.AlignTop }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: Theme.s1
                Text { renderType: Theme.textCrisp; Layout.fillWidth: true; text: qsTr("Your home folder’s restore points are locked")
                       color: Theme.swText; font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: Font.DemiBold; elide: Text.ElideRight }
                Text { renderType: Theme.textCrisp; Layout.fillWidth: true; wrapMode: Text.WordWrap
                       text: qsTr("Only an administrator may open them now. Allow this account to look inside, read-only: you still see only files you could open then. Asks for your password once.")
                       color: Theme.swBody; font.family: Theme.fUi; font.pixelSize: Theme.tLabel }
            }
            SetButton { text: qsTr("Allow browsing…"); icon: "key"; tone: br.tone; busy: unlockProc.running; busyText: qsTr("Waiting for password…")
                        Layout.alignment: Qt.AlignTop; onClicked: br.unlockHome() }
        }

        // ── LIST MODE: filters ──
        RowLayout {
            visible: br.mode === "list"
            Layout.fillWidth: true
            spacing: Theme.s4
            SetChoice {
                id: cfgChoice
                tone: br.tone
                value: br.fCfg
                options: [{ value: "all", label: qsTr("All") }, { value: "root", label: qsTr("System") }, { value: "home", label: qsTr("Home") }]
                onChosen: function (v) { br.fCfg = v; br.cur = 0; }
            }
            SetChoice {
                id: kindChoice
                tone: br.tone
                segmentLimit: 0
                value: br.fKind
                options: [{ value: "any", label: qsTr("Any kind") }, { value: "auto", label: qsTr("Hourly and daily") },
                          { value: "update", label: qsTr("Updates") }, { value: "manual", label: qsTr("Made by you") }]
                onChosen: function (v) { br.fKind = v; br.cur = 0; }
            }
            SetField {
                id: searchField
                Layout.fillWidth: true
                placeholder: qsTr("Search by date or description")
                onEdited: function (t) { br.query = t; br.cur = 0; }
                Keys.onDownPressed: listView.forceActiveFocus()
                Accessible.name: qsTr("Search restore points")
            }
        }
        Text {
            visible: br.mode === "list"
            renderType: Theme.textCrisp
            Layout.fillWidth: true
            textFormat: Text.PlainText
            text: br.listError !== "" ? (br.listRead ? br.listError + " " + qsTr("The list below is from the last good read.") : br.listError)
                : !br.listRead ? qsTr("Reading the restore points…")
                : br.points.length === 0 ? qsTr("No restore points yet. Create one above; the system also makes one every hour and before every update.")
                : br.shown.length === br.points.length ? br.plural(br.points.length, qsTr("1 restore point"), qsTr("%1 restore points")) + " · " + qsTr("double-click or press Enter to look inside")
                : qsTr("%1 of %2 restore points shown").arg(br.shown.length).arg(br.points.length)
            color: br.listError !== "" ? Theme.swWarn : Theme.swBody
            font.family: Theme.fUi; font.pixelSize: Theme.tLabel
            wrapMode: Text.WordWrap
        }

        Loader { Layout.fillWidth: true; active: br.resultText !== "" && br.mode === "list"; visible: active; sourceComponent: resultComp }

        // ── LIST MODE: the points ──
        Item {
            visible: br.mode === "list" && br.shown.length > 0
            Layout.fillWidth: true
            Layout.preferredHeight: Math.min(360, br.shown.length * 44 + 2)
            ListView {
                id: listView
                anchors.fill: parent
                clip: true
                model: br.shown
                currentIndex: br.cur
                boundsBehavior: Flickable.StopAtBounds
                reuseItems: true
                keyNavigationEnabled: false
                activeFocusOnTab: true
                highlightMoveDuration: 0
                ScrollRail { flick: listView }
                Accessible.role: Accessible.List
                Accessible.name: qsTr("Restore points")
                Keys.onPressed: function (ev) {
                    var n = br.shown.length;
                    if (n === 0) return;
                    if (ev.key === Qt.Key_Down) br.cur = Math.min(n - 1, br.cur + 1);
                    else if (ev.key === Qt.Key_Up) { if (br.cur === 0) { searchField.focusField(); } else br.cur = br.cur - 1; }
                    else if (ev.key === Qt.Key_PageDown) br.cur = Math.min(n - 1, br.cur + 8);
                    else if (ev.key === Qt.Key_PageUp) br.cur = Math.max(0, br.cur - 8);
                    else if (ev.key === Qt.Key_Home) br.cur = 0;
                    else if (ev.key === Qt.Key_End) br.cur = n - 1;
                    else if (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) br.openPoint(br.shown[br.cur]);
                    else if (ev.key === Qt.Key_Z && (ev.modifiers & Qt.ControlModifier)) br.undoLast();
                    else if (ev.key === Qt.Key_Menu || (ev.key === Qt.Key_F10 && (ev.modifiers & Qt.ShiftModifier))) br.pointMenu(br.shown[br.cur]);
                    else return;
                    listView.positionViewAtIndex(br.cur, ListView.Contain);
                    ev.accepted = true;
                }
                delegate: Item {
                    id: pr
                    required property var modelData
                    required property int index
                    width: listView.width - Theme.s4
                    height: 44
                    readonly property bool on: pr.index === br.cur
                    RoseFace {
                        plain: true; asRow: true; on: pr.on; pressed: rfTap1.pressed; hot: pHov.hovered; rowLit: listView.activeFocus ? 0.5 : 0.28
                        anchors.fill: parent
                        anchors.topMargin: 1
                        anchors.bottomMargin: 1
                        radius: Theme.r1
                        color: pr.on ? Theme.soften(Theme.weave, listView.activeFocus ? 0.20 : 0.12)
                             : (pHov.hovered ? Theme.soften(Theme.washInk, Theme.aWash) : "transparent")
                        border.width: pr.on && listView.activeFocus ? 1 : 0
                        border.color: Theme.soften(Theme.weaveGlow, 0.55)
                    }
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Theme.s5
                        anchors.rightMargin: Theme.s5
                        spacing: Theme.s5
                        SetGlyph { mx: Theme.mx; name: br.kindGlyph(pr.modelData); size: 14; color: pr.on ? Theme.weaveGlow : Theme.swBody }
                        Text { renderType: Theme.textCrisp; textFormat: Text.PlainText; text: br.whenText(pr.modelData); color: Theme.textValue
                               font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: Font.DemiBold
                               Layout.preferredWidth: 190; elide: Text.ElideRight }
                        Text { renderType: Theme.textCrisp; textFormat: Text.PlainText; text: br.kindText(pr.modelData) + (pr.modelData.description !== "" ? " · " + pr.modelData.description : "")
                               color: Theme.swBody; font.family: Theme.fUi; font.pixelSize: Theme.tLabel
                               Layout.fillWidth: true; elide: Text.ElideRight }
                        Text { renderType: Theme.textCrisp; textFormat: Text.PlainText; text: br.placeText(pr.modelData.config) + (pr.modelData.open ? "" : " · " + qsTr("locked"))
                               color: pr.modelData.open ? Theme.swLabel : Theme.swWarn; font.family: Theme.fUi; font.pixelSize: Theme.tLabel
                               horizontalAlignment: Text.AlignRight; Layout.preferredWidth: 130; elide: Text.ElideRight }
                    }
                    HoverHandler { id: pHov; cursorShape: Qt.PointingHandCursor }
                    TapHandler {
                        id: rfTap1
                        onTapped: { br.cur = pr.index; listView.forceActiveFocus(); }
                        onDoubleTapped: { br.cur = pr.index; br.openPoint(pr.modelData); }
                    }
                    TapHandler { acceptedButtons: Qt.RightButton; onTapped: { br.cur = pr.index; br.pointMenu(pr.modelData); } }
                    Accessible.role: Accessible.ListItem
                    Accessible.name: br.whenText(pr.modelData) + ", " + br.kindText(pr.modelData) + ", " + br.placeText(pr.modelData.config)
                    Accessible.selected: pr.on
                }
            }
        }
        RowLayout {
            visible: br.mode === "list" && br.shown.length > 0
            Layout.fillWidth: true
            spacing: Theme.s4
            Item { Layout.fillWidth: true }
            SetButton {
                visible: !!br.shown[br.cur] && br.shown[br.cur].config === "root"
                text: qsTr("Restore system to this point…"); icon: "refresh"; ghost: true; tone: br.tone
                tip: qsTr("All system files go back to how they were then; your home folder is not touched. Restart needed.")
                onClicked: br.systemRestore(br.shown[br.cur].num)
            }
            SetButton {
                text: qsTr("Look inside"); icon: "folder"; primary: true; tone: br.tone
                keys: qsTr("Enter")
                onClicked: br.openPoint(br.shown[br.cur])
            }
        }

        // ── FILES MODE: where we are ──
        RowLayout {
            visible: br.mode === "files"
            Layout.fillWidth: true
            spacing: Theme.s4
            SetButton { text: qsTr("All restore points"); icon: "chevl"; ghost: true; small: true; tone: br.tone; keys: qsTr("Esc"); onClicked: br.backToList() }
            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                textFormat: Text.PlainText
                text: br.openPt ? br.whenText(br.openPt) + " · " + br.kindText(br.openPt) + " · " + br.placeText(br.openPt.config) : ""
                color: Theme.swText; font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: Font.DemiBold
                elide: Text.ElideRight
            }
            SetChip { text: qsTr("Read-only"); tone: "dim" }
        }
        Flow {
            visible: br.mode === "files"
            Layout.fillWidth: true
            spacing: Theme.s1
            Repeater {
                model: br.mode === "files" ? br.crumbs() : []
                delegate: Row {
                    id: cr
                    required property var modelData
                    required property int index
                    spacing: Theme.s1
                    Text { visible: cr.index > 0; text: "›"; color: Theme.swLabel; renderType: Theme.textCrisp
                           font.family: Theme.fUi; font.pixelSize: Theme.tBody; anchors.verticalCenter: parent.verticalCenter }
                    SetButton { small: true; ghost: true; tone: br.tone; text: cr.modelData.label
                                checked: cr.modelData.rel === br.rel; onClicked: br.go(cr.modelData.rel) }
                }
            }
        }

        Loader { Layout.fillWidth: true; active: br.resultText !== "" && br.mode === "files"; visible: active; sourceComponent: resultComp }

        // ── FILES MODE: the folder ──
        Item {
            visible: br.mode === "files"
            Layout.fillWidth: true
            Layout.preferredHeight: 360
            ListView {
                id: filesView
                anchors.fill: parent
                clip: true
                model: br.entries
                currentIndex: br.fcur
                boundsBehavior: Flickable.StopAtBounds
                reuseItems: true
                keyNavigationEnabled: false
                activeFocusOnTab: true
                highlightMoveDuration: 0
                ScrollRail { flick: filesView }
                Accessible.role: Accessible.List
                Accessible.name: qsTr("Files in the restore point")
                Keys.onPressed: function (ev) {
                    var n = br.entries.length;
                    if (br.sheetOpen) return;
                    if (br.lsBusy && ev.key !== Qt.Key_Escape) { ev.accepted = true; return; }
                    if (ev.key === Qt.Key_Escape) { br.backToList(); ev.accepted = true; return; }
                    if (ev.key === Qt.Key_Backspace || (ev.key === Qt.Key_Left && (ev.modifiers & Qt.AltModifier)) || (ev.key === Qt.Key_Up && (ev.modifiers & Qt.AltModifier))) { br.up(); ev.accepted = true; return; }
                    if (n === 0) return;
                    if (ev.key === Qt.Key_Down) br.fcur = Math.min(n - 1, br.fcur + 1);
                    else if (ev.key === Qt.Key_Up) br.fcur = Math.max(0, br.fcur - 1);
                    else if (ev.key === Qt.Key_PageDown) br.fcur = Math.min(n - 1, br.fcur + 8);
                    else if (ev.key === Qt.Key_PageUp) br.fcur = Math.max(0, br.fcur - 8);
                    else if (ev.key === Qt.Key_Home) br.fcur = 0;
                    else if (ev.key === Qt.Key_End) br.fcur = n - 1;
                    else if (ev.key === Qt.Key_Space) br.toggleMark(br.entries[br.fcur].name);
                    else if (ev.key === Qt.Key_A && (ev.modifiers & Qt.ControlModifier)) br.markAll();
                    else if (ev.key === Qt.Key_Z && (ev.modifiers & Qt.ControlModifier)) br.undoLast();
                    else if (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) br.activate(br.entries[br.fcur]);
                    else if (ev.key === Qt.Key_Menu || (ev.key === Qt.Key_F10 && (ev.modifiers & Qt.ShiftModifier))) br.fileMenu(br.entries[br.fcur]);
                    else return;
                    filesView.positionViewAtIndex(br.fcur, ListView.Contain);
                    ev.accepted = true;
                }
                delegate: Item {
                    id: fr
                    required property var modelData
                    required property int index
                    width: filesView.width - Theme.s4
                    height: 36
                    readonly property bool on: fr.index === br.fcur
                    readonly property bool marked: br.marked[fr.modelData.name] === true
                    Rectangle {
                        anchors.fill: parent
                        anchors.topMargin: 1
                        anchors.bottomMargin: 1
                        radius: Theme.r1
                        color: fr.marked ? Theme.soften(Theme.weave, 0.22)
                             : fr.on ? Theme.soften(Theme.weave, filesView.activeFocus ? 0.14 : 0.08)
                             : (fHov.hovered ? Theme.soften(Theme.washInk, Theme.aWash) : "transparent")
                        border.width: fr.on && filesView.activeFocus ? 1 : 0
                        border.color: Theme.soften(Theme.weaveGlow, 0.55)
                    }
                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: Theme.s4
                        anchors.rightMargin: Theme.s5
                        spacing: Theme.s4
                        Rectangle {
                            Layout.preferredWidth: 14; Layout.preferredHeight: 14; radius: Theme.rTick
                            color: fr.marked ? Theme.weave : "transparent"
                            border.width: 1; border.color: fr.marked ? Theme.weaveGlow : Theme.soften(Theme.swText, 0.35)
                            SetGlyph { mx: Theme.mx; anchors.centerIn: parent; visible: fr.marked; name: "check"; size: 10; color: Theme.void_ }
                            TapHandler { onTapped: { br.fcur = fr.index; br.toggleMark(fr.modelData.name); filesView.forceActiveFocus(); } }
                            Accessible.role: Accessible.CheckBox
                            Accessible.name: qsTr("Mark %1").arg(fr.modelData.name)
                            Accessible.checked: fr.marked
                        }
                        Item {                                    // T-0171: a folder or a file of an older day wears its own picture, as in Files
                            implicitWidth: 14; implicitHeight: 14
                            LookIcons.Art { id: frArt; visible: frArt.drawn; anchors.centerIn: parent; size: 16; opacity: fr.modelData.readable ? 1 : 0.5
                                            source: fr.modelData.kind === "link" ? "" : LookIcons.fileArt(String(fr.modelData.name || ""), fr.modelData.kind === "dir") }
                            SetGlyph { mx: Theme.mx; visible: !frArt.drawn; name: fr.modelData.kind === "dir" ? "folder" : "file"; size: 14
                                       color: fr.modelData.readable ? (fr.modelData.kind === "dir" ? Theme.weaveGlow : Theme.swBody) : Theme.swLabel }
                        }
                        Text { renderType: Theme.textCrisp; Layout.fillWidth: true; elide: Text.ElideMiddle
                               textFormat: Text.PlainText
                               text: fr.modelData.name + (fr.modelData.kind === "link" ? "  →  " + fr.modelData.target : "")
                               color: fr.modelData.readable ? Theme.swText : Theme.swLabel; font.family: Theme.fUi; font.pixelSize: Theme.tBody }
                        Text { renderType: Theme.textCrisp; Layout.preferredWidth: 76; horizontalAlignment: Text.AlignRight
                               textFormat: Text.PlainText
                               text: fr.modelData.kind === "file" ? br.human(fr.modelData.size) : ""
                               color: Theme.swBody; font.family: Theme.fUi; font.features: ({ "tnum": 1 }); font.pixelSize: Theme.tLabel }
                        Text { renderType: Theme.textCrisp; Layout.preferredWidth: 150; horizontalAlignment: Text.AlignRight
                               textFormat: Text.PlainText; text: br.mtimeText(fr.modelData.mtime); color: Theme.textSoft; font.family: Theme.fUi; font.features: ({ "tnum": 1 }); font.pixelSize: Theme.tLabel }
                        Item {
                            Layout.preferredWidth: 128; Layout.preferredHeight: 24
                            SetChip { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter
                                      visible: fr.modelData.now === "gone" || fr.modelData.now === "changed"
                                      text: br.nowText(fr.modelData); tone: fr.modelData.now === "gone" ? "warn" : "dim" }
                        }
                    }
                    HoverHandler { id: fHov; cursorShape: Qt.PointingHandCursor }
                    TapHandler {
                        acceptedModifiers: Qt.NoModifier
                        onTapped: { br.fcur = fr.index; filesView.forceActiveFocus(); }
                        onDoubleTapped: { br.fcur = fr.index; br.activate(fr.modelData); }
                    }
                    TapHandler { acceptedModifiers: Qt.ControlModifier; onTapped: { br.fcur = fr.index; br.toggleMark(fr.modelData.name); filesView.forceActiveFocus(); } }
                    TapHandler { acceptedButtons: Qt.RightButton; onTapped: { br.fcur = fr.index; br.fileMenu(fr.modelData); } }
                    Accessible.role: Accessible.ListItem
                    Accessible.name: fr.modelData.name + (br.nowText(fr.modelData) !== "" ? ", " + br.nowText(fr.modelData) : "")
                    Accessible.selected: fr.on
                }
            }
            Text {
                anchors.centerIn: parent
                width: parent.width - 2 * Theme.s8
                visible: br.lsBusy || br.lsNote !== ""
                renderType: Theme.textCrisp
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                textFormat: Text.PlainText
                text: br.lsBusy ? qsTr("Reading…") : br.lsNote
                color: Theme.swBody; font.family: Theme.fUi; font.pixelSize: Theme.tBody
            }
        }
        RowLayout {
            visible: br.mode === "files"
            Layout.fillWidth: true
            spacing: Theme.s4
            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                elide: Text.ElideRight
                textFormat: Text.PlainText
                text: br.markedNames.length > 0 ? br.plural(br.markedNames.length, qsTr("1 item marked"), qsTr("%1 items marked"))
                    : (br.truncated ? qsTr("Only the first 5000 items are shown") : br.plural(br.entries.length, qsTr("1 item"), qsTr("%1 items")))
                color: Theme.swBody; font.family: Theme.fUi; font.pixelSize: Theme.tLabel
            }
            SetButton { text: qsTr("Up"); icon: "up"; ghost: true; small: true; tone: br.tone; keys: qsTr("Backspace"); visible: br.rel !== ""; onClicked: br.up() }
            SetButton { text: qsTr("Show in Files"); icon: "folder"; ghost: true; small: true; tone: br.tone
                        tip: qsTr("Opens this folder of the restore point in Files (read-only)")
                        enabled: br.lsPath !== ""; onClicked: br.showInFiles(br.lsPath) }
            SetButton { text: br.markedNames.length > 1 ? qsTr("Restore %1…").arg(br.markedNames.length) : qsTr("Restore…"); icon: "undo"; primary: true; tone: br.tone
                        enabled: br.entries.length > 0 && !br.busy; busy: br.busy; busyText: qsTr("Restoring…")
                        onClicked: br.askRestore(br.targets()) }
        }
        // the whole point, plainly
        RowLayout {
            visible: br.mode === "files" && br.openPt !== null
            Layout.fillWidth: true
            spacing: Theme.s5
            Item {
                Layout.alignment: Qt.AlignTop; implicitWidth: 14; implicitHeight: 14
                LookIcons.Art { id: whereArt; visible: whereArt.drawn; anchors.centerIn: parent; size: 16; name: br.isSystem ? "" : "folder" }
                SetGlyph { mx: Theme.mx; visible: !whereArt.drawn; name: br.isSystem ? "refresh" : "folder"; size: 14; color: Theme.swBody }
            }
            Text {
                renderType: Theme.textCrisp
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                textFormat: Text.PlainText
                text: br.isSystem
                      ? qsTr("Whole system: every system file goes back to how it was then, through a safety restore point first. Your home folder is not touched. The computer has to restart to finish.")
                      : qsTr("Whole folders: mark them and choose Restore → Replace. Each folder’s current contents are kept, so Undo puts them back. Nothing else in your home folder changes.")
                color: Theme.swBody; font.family: Theme.fUi; font.pixelSize: Theme.tLabel
            }
            SetButton { visible: br.isSystem && br.openPt !== null; text: qsTr("Restore system…"); icon: "refresh"; ghost: true; tone: br.tone
                        Layout.alignment: Qt.AlignTop; onClicked: br.systemRestore(br.openPt.num) }
        }

        // earlier restores made from here that can still be undone
        Repeater {
            model: br.mode === "list" ? br.restores.filter(function (r) { return r.canUndo; }).slice(0, 3) : []
            delegate: RowLayout {
                id: rr
                required property var modelData
                Layout.fillWidth: true
                spacing: Theme.s5
                SetGlyph { mx: Theme.mx; name: "history"; size: 14; color: Theme.swBody }
                Text { renderType: Theme.textCrisp; Layout.fillWidth: true; elide: Text.ElideMiddle
                       textFormat: Text.PlainText
                       text: qsTr("Restored “%1” on %2").arg(rr.modelData.name).arg(Qt.formatDateTime(new Date(rr.modelData.when * 1000), ("d MMM, " + Prefs.timeFmt)))
                             + (rr.modelData.mode === "replace" ? " · " + qsTr("replaced the one there") : "")
                       color: Theme.swBody; font.family: Theme.fUi; font.pixelSize: Theme.tLabel }
                SetButton { text: qsTr("Undo"); icon: "undo"; small: true; ghost: true; tone: br.tone; busy: undoProc.running; busyText: qsTr("Undoing…")
                            onClicked: br.undoIds([rr.modelData.state === "system-done" ? rr.modelData.id + "|" + rr.modelData.helperId : rr.modelData.id]) }
            }
        }
        // restores that did not finish and still hold a half-made copy, or the item they moved aside (HF4):
        // nothing is removed by itself; the person can remove the half-made copy (never the kept item)
        Repeater {
            model: br.mode === "list" ? br.restores.filter(function (r) { return r.canClean || (r.kept && r.kept !== ""); }).slice(0, 3) : []
            delegate: RowLayout {
                id: fr2
                required property var modelData
                Layout.fillWidth: true
                spacing: Theme.s5
                SetGlyph { mx: Theme.mx; name: "warn"; size: 14; color: Theme.swWarn }
                Text { renderType: Theme.textCrisp; Layout.fillWidth: true; wrapMode: Text.WordWrap
                       textFormat: Text.PlainText
                       text: qsTr("Restoring “%1” on %2 did not finish").arg(fr2.modelData.name).arg(Qt.formatDateTime(new Date(fr2.modelData.when * 1000), ("d MMM, " + Prefs.timeFmt)))
                             + (fr2.modelData.canClean ? " · " + (fr2.modelData.partialSize > 0 ? qsTr("a half-made copy uses %1").arg(br.human(fr2.modelData.partialSize)) : qsTr("a half-made copy is kept"))
                                                        : "")
                             + (fr2.modelData.kept && fr2.modelData.kept !== "" ? " · " + qsTr("the item that was there is kept safe at %1").arg(fr2.modelData.kept) : "")
                       color: Theme.swBody; font.family: Theme.fUi; font.pixelSize: Theme.tLabel }
                SetButton { visible: fr2.modelData.canClean === true; text: qsTr("Remove half-made copy"); icon: "trash"; small: true; ghost: true; tone: br.tone
                            busy: cleanProc.running; busyText: qsTr("Removing…"); onClicked: br.cleanRec(fr2.modelData) }
            }
        }
    }

    // ═══ the sheet: how to bring it back (modal over the browser) ═══════════════════════════════════
    Rectangle {
        anchors.fill: parent
        visible: br.sheetOpen
        color: Theme.soften(Theme.void_, 0.55)
        radius: Theme.r2
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onClicked: br.sheetOpen = false; Accessible.ignored: true }
        Accessible.ignored: true
    }
    FocusScope {
        id: sheet
        visible: br.sheetOpen
        width: Math.min(br.width - 2 * Theme.s8, 560)
        height: sheetCol.implicitHeight + 2 * Theme.s7
        anchors.horizontalCenter: parent.horizontalCenter
        y: Math.max(Theme.s6, Math.round((br.height - height) / 3))
        Accessible.role: Accessible.Dialog
        Accessible.name: br.sheetTitle()
        Keys.onEscapePressed: br.sheetOpen = false
        Keys.onPressed: function (ev) {
            var opts = br.canInPlace ? ["keep-both", "replace", "to-folder"] : ["to-folder"];
            var i = opts.indexOf(br.sheetMode);
            if (ev.key === Qt.Key_Down) { br.sheetMode = opts[Math.min(opts.length - 1, i + 1)]; ev.accepted = true; }
            else if (ev.key === Qt.Key_Up) { br.sheetMode = opts[Math.max(0, i - 1)]; ev.accepted = true; }
            else if ((ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) && !destField.inputItem.activeFocus) { br.startRestore(); ev.accepted = true; }
            else if (ev.key === Qt.Key_O && (ev.modifiers & Qt.ControlModifier)) { br.sheetMode = "to-folder"; br.pickFolder(); ev.accepted = true; }
        }
        StartSlab { anchors.fill: parent; cornerRadius: Theme.r2; level: 2; floorOn: true }
        Rectangle { visible: !Theme.mxBleed; anchors.fill: parent; radius: Theme.r2; color: "transparent"; border.width: 1; border.color: Theme.soften(Theme.weaveGlow, 0.35) }
        BoardFrame { anchors.fill: parent; anchors.margins: Theme.s4; pool: false }          // T-0218: the sheet's one wine line, inside its edge
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; Accessible.ignored: true }   // a click on the sheet does not close it
        ColumnLayout {
            id: sheetCol
            x: Theme.s7
            y: Theme.s7
            width: parent.width - 2 * Theme.s7
            spacing: Theme.s4
            Text { renderType: Theme.textCrisp; Layout.fillWidth: true; elide: Text.ElideMiddle; textFormat: Text.PlainText; text: br.sheetTitle()
                   color: Theme.swText; font.family: Theme.fUiTitle; font.pixelSize: Theme.tTitle; font.weight: Font.DemiBold }
            Text { renderType: Theme.textCrisp; Layout.fillWidth: true; wrapMode: Text.WordWrap; textFormat: Text.PlainText; text: br.sheetSub()
                   color: Theme.textSoft; font.family: Theme.fUi; font.pixelSize: Theme.tLabel }
            Repeater {
                model: br.canInPlace
                       ? [{ v: "keep-both", t: qsTr("Keep both"),
                            s: br.isSystem ? qsTr("The restored copy goes beside the current one, named “…restored-<date>”. Asks for your password.")
                                           : qsTr("The restored copy goes beside the current one, named “… (restored <date>)”. If it is gone now, it simply goes back to its place.") },
                          { v: "replace", t: qsTr("Replace the current one"),
                            s: br.isSystem ? qsTr("The current one is kept by the system, so Undo puts it back. Asks for your password.")
                                           : qsTr("The current one is kept in Recovery’s records, so Undo puts it back.") },
                          { v: "to-folder", t: qsTr("Put it in a folder I choose"), s: qsTr("Nothing on the computer is replaced; a name already there gets “(restored …)” added.") }]
                       : [{ v: "to-folder", t: qsTr("Put it in a folder I choose"),
                            s: br.isSystem ? qsTr("A copy you own; nothing on the system changes.") : qsTr("This is outside your own home folder, so it can only be copied to a folder of yours.") }]
                delegate: Item {
                    id: opt
                    required property var modelData
                    Layout.fillWidth: true
                    implicitHeight: optCol.implicitHeight + 2 * Theme.s3
                    readonly property bool on: br.sheetMode === opt.modelData.v
                    RoseFace { plain: true; asRow: true; on: opt.on; pressed: rfTap2.pressed; hot: oHov.hovered; anchors.fill: parent; radius: Theme.r1
                                color: opt.on ? Theme.soften(Theme.weave, 0.16) : (oHov.hovered ? Theme.soften(Theme.washInk, Theme.aWash) : "transparent")
                                border.width: opt.on ? 1 : 0; border.color: Theme.soften(Theme.weaveGlow, 0.5) }
                    Rectangle { x: Theme.s4; y: Theme.s4; width: 14; height: 14; radius: Theme.rFull; color: "transparent"
                                border.width: 1; border.color: opt.on ? Theme.weaveGlow : Theme.soften(Theme.swText, 0.4)
                                Rectangle { anchors.centerIn: parent; width: 6; height: 6; radius: Theme.rFull; color: Theme.weaveGlow; visible: opt.on } }
                    ColumnLayout {
                        id: optCol
                        x: Theme.s4 + 14 + Theme.s4
                        y: Theme.s3
                        width: parent.width - x - Theme.s4
                        spacing: Theme.s1
                        Text { renderType: Theme.textCrisp; Layout.fillWidth: true; textFormat: Text.PlainText; text: opt.modelData.t; color: Theme.swText
                               font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: Font.DemiBold }
                        Text { renderType: Theme.textCrisp; Layout.fillWidth: true; wrapMode: Text.WordWrap; textFormat: Text.PlainText; text: opt.modelData.s
                               color: Theme.swBody; font.family: Theme.fUi; font.pixelSize: Theme.tLabel }
                    }
                    HoverHandler { id: oHov; cursorShape: Qt.PointingHandCursor }
                    TapHandler { id: rfTap2; onTapped: { br.sheetMode = opt.modelData.v; sheet.forceActiveFocus(); } }
                    Accessible.role: Accessible.RadioButton
                    Accessible.name: opt.modelData.t
                    Accessible.checked: opt.on
                }
            }
            RowLayout {
                visible: br.sheetMode === "to-folder"
                Layout.fillWidth: true
                spacing: Theme.s4
                SetField { id: destField; Layout.fillWidth: true; text: br.sheetDest; placeholder: qsTr("Folder to restore into")
                           onEdited: function (t) { br.sheetDest = t; } onAccepted: br.startRestore()
                           Accessible.name: qsTr("Folder to restore into") }
                SetButton { text: qsTr("Choose…"); icon: "folder"; small: true; tone: br.tone; busy: pickProc.running; busyText: qsTr("Choosing…"); keys: qsTr("Ctrl+O"); onClicked: br.pickFolder() }
            }
            Text { visible: br.sheetNote !== ""; renderType: Theme.textCrisp; Layout.fillWidth: true; wrapMode: Text.WordWrap
                   textFormat: Text.PlainText
                   text: br.sheetNote; color: Theme.swWarn; font.family: Theme.fUi; font.pixelSize: Theme.tLabel }
            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: Theme.s3
                spacing: Theme.s4
                Item { Layout.fillWidth: true }
                SetButton { text: qsTr("Cancel"); ghost: true; tone: br.tone; keys: qsTr("Esc"); onClicked: br.sheetOpen = false }
                SetButton { text: br.sheetMode === "replace" ? qsTr("Replace") : qsTr("Restore"); primary: true; icon: "undo"; tone: br.tone
                            keys: qsTr("Enter"); onClicked: br.startRestore() }
            }
        }
    }
}
