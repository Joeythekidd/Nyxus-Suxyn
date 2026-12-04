pragma ComponentBehavior: Bound
// Nyxus Suxyn — MAIL (Q-039a, 2026-12-04). A native mail client in the shell's glass, the way Apple Mail,
// Outlook and Thunderbird work: accounts on the left, the message list in the middle, the message on the right.
//
// DECISION (ledger row app-mail, "Thunderbird or native"): NATIVE, over standard IMAP + SMTP (mail-io.py,
// Python standard library only), so mail looks and behaves like the rest of Nyxus. Gmail, Outlook, iCloud,
// Yahoo and Fastmail sign in with an APP PASSWORD (their OAuth needs a client registered with each company);
// Proton works through its Bridge. Thunderbird stays installed and untouched for anyone who prefers it —
// More ▸ "Open Thunderbird" — and Mail never opens a Thunderbird compose window.
//
//   ACCOUNTS  a setup sheet with provider presets, the app-password help and link for each, Advanced
//             servers/ports/security, a real sign-in test with plain-words errors; passwords go to the
//             system keyring (secret-tool) or, without one, a private 0600 file; several accounts; per-account
//             name and signature; remove (mail stays on the server)
//   FOLDERS   every server folder, nested, special folders first (Inbox, Drafts, Sent, Archive, Junk, Trash)
//             with unread counts; local Drafts that are never lost; All inboxes with two or more accounts
//   LIST      newest first, grouped Today / Yesterday / This week / Earlier; unread dot, star, attachment,
//             replied marks; conversations (threads) with a count; filter All / Unread / Starred / Files;
//             search as you type (here) and Enter (the server); multi-select with Ctrl / Shift; right-click;
//             drag messages onto a folder to move them
//   READING   sender, recipients, date; safe rich text (no scripts, forms or trackers; pictures from the
//             internet blocked until "Show pictures"); Reader / Original (the sender's own colours on paper);
//             attachments: open or save (Nyxus Save dialog); the rest of the conversation; unsubscribe link;
//             a link shows where it really goes before it opens
//   ACTIONS   reply, reply all, forward, archive, delete (Trash; in Trash: for good, asked first), junk,
//             move, mark read / unread, star — toolbar, keys and menus
//   COMPOSE   To / Cc / Bcc with address completion, subject, body, signature, attachments (Nyxus Open dialog,
//             or drop files), quoted replies, drafts saved every 2 s, Send with a 5-second Undo
//   ALWAYS    checks for new mail every few minutes (Preferences), notifies, works offline from its cache.
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import "MailPalette.js" as Paper
import "./appkit"

AppWindow {
    id: win

    titleText: qsTr("Mail")
    iconName: "nyxus-mail"
    escCloses: false
    subtitleText: win.composeOn ? qsTr("New message") : win.curAcct ? (win.folderLabel + " — " + win.curAcct.email) : qsTr("Set up mail")
    open: Bus.mailOpen
    onDismissed: { win.saveDraftNow(); Bus.mailOpen = false; }
    implicitWidth: 1220
    implicitHeight: 780
    minimumSize: Qt.size(860, 520)

    // ══ STATE ══════════════════════════════════════════════════════════════════════════════════
    readonly property string io: decodeURIComponent(String(Qt.resolvedUrl("mail-io.py")).replace(/^file:\/\//, ""))
    property bool started: false
    property var prefs: ({ checkEvery: 5, notify: true, markRead: 1, remote: "block", threads: true })
    property bool keyring: false
    property var presets: []
    property var accounts: []
    property var folders: ({})            // account id -> folder rows
    property string acctId: ""
    property string folder: "INBOX"       // a folder name, or "@drafts" (local drafts) / "@all" (all inboxes)
    readonly property var curAcct: { for (var i = 0; i < win.accounts.length; i++) if (win.accounts[i].id === win.acctId) return win.accounts[i]; return null; }
    readonly property var curFolderRow: { var fl = win.folders[win.acctId] || []; for (var i = 0; i < fl.length; i++) if (fl[i].name === win.folder) return fl[i]; return null; }
    readonly property string folderLabel: win.folder === "@drafts" ? qsTr("Drafts on this computer") : win.folder === "@all" ? qsTr("All inboxes") : win.curFolderRow ? win.curFolderRow.label : win.folder
    readonly property string folderUse: win.folder === "@drafts" ? "localdrafts" : win.folder === "@all" ? "inbox" : win.curFolderRow ? win.curFolderRow.use : ""
    property var msgs: []
    property var drafts: []
    property var contacts: []
    property string filter: "all"          // all | unread | starred | files
    property string query: ""
    property bool serverResults: false
    property bool syncing: false
    property string listError: ""
    property real syncedAt: 0
    property var sel: ({})                 // key -> true   (key = acct + ":" + folder + ":" + uid)
    property string curKey: ""
    property int anchorIdx: -1
    property var body: null
    property bool bodyLoading: false
    property string bodyError: ""
    property bool showRemote: false
    property bool original: false
    property string hoverLink: ""
    property string notice: ""
    property string sheet: ""              // "" | setup | account | prefs
    // compose
    property bool composeOn: false
    property var draft: ({})
    property bool showCc: false
    property int undoLeft: 0
    property var pendingSend: null
    property string sendError: ""

    function say(m) { win.notice = String(m || ""); noticeT.restart(); }
    Timer { id: noticeT; interval: 4500; onTriggered: win.notice = "" }
    function keyOf(m) { return (m.acct || win.acctId) + ":" + (m.folder || win.folder) + ":" + m.uid; }
    function acctById(id) { for (var i = 0; i < win.accounts.length; i++) if (win.accounts[i].id === id) return win.accounts[i]; return null; }
    function initials(n, e) {
        var s = String(n || e || "?").replace(/["']/g, "").trim();
        var p = s.split(/[\s.@_-]+/).filter(function (x) { return x.length; });
        return ((p[0] || "?").charAt(0) + (p.length > 1 ? p[1].charAt(0) : "")).toUpperCase();
    }
    readonly property var avatarTones: [Theme.iceCyan, Theme.copper, Theme.violet, Theme.azure, Theme.gold, Theme.plum]
    function tone(s) { var h = 0, t = String(s || ""); for (var i = 0; i < t.length; i++) h = (h * 31 + t.charCodeAt(i)) & 0xffff; return win.avatarTones[h % win.avatarTones.length]; }
    function who(a) { return a ? (a.name && a.name.length ? a.name : a.email) : ""; }
    function whoList(l) { return (l || []).map(function (a) { return win.who(a); }).join(", "); }
    function addrList(l) { return (l || []).map(function (a) { return a.name ? a.name + " <" + a.email + ">" : a.email; }).join(", "); }
    function when(ts) {
        if (!ts) return "";
        var d = new Date(ts * 1000), now = new Date();
        var day0 = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime();
        if (d.getTime() >= day0) return Qt.formatTime(d, "hh:mm");
        if (d.getTime() >= day0 - 86400000) return qsTr("Yesterday");
        if (d.getTime() >= day0 - 6 * 86400000) return Qt.formatDate(d, "ddd");
        if (d.getFullYear() === now.getFullYear()) return Qt.formatDate(d, "d MMM");
        return Qt.formatDate(d, "d MMM yyyy");
    }
    function groupOf(ts) {
        var now = new Date(), day0 = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime() / 1000;
        if (ts >= day0) return qsTr("Today");
        if (ts >= day0 - 86400) return qsTr("Yesterday");
        if (ts >= day0 - 6 * 86400) return qsTr("This week");
        if (ts >= day0 - 30 * 86400) return qsTr("This month");
        return qsTr("Earlier");
    }
    function fmtSize(n) { return n < 1024 ? n + " B" : n < 1048576 ? Math.round(n / 1024) + " KB" : (n / 1048576).toFixed(1) + " MB"; }

    // ══ HELPER CALLS (three lanes: network, reading, local) ═════════════════════════════════════
    component Lane: Item {
        id: lane
        property var q: []
        property var cb: null
        property bool busy: false
        readonly property bool active: lane.busy || lane.q.length > 0
        function run(args, cb, input) { lane.q = lane.q.concat([{ args: args, cb: cb || null, input: input === undefined ? null : String(input) }]); lane.pump(); }
        function pump() {
            if (lane.busy || proc.running || !lane.q.length) return;
            var j = lane.q[0];
            lane.q = lane.q.slice(1);
            lane.cb = j.cb;
            lane.busy = true;
            proc.input = j.input;
            proc.stdinEnabled = true;             // a closed stdin for the ones that read none (passwords come this way)
            proc.command = ["python3", win.io].concat(j.args);
            proc.running = true;
        }
        function done(text) {
            var r = { ok: false, error: qsTr("That did not work.") };
            try { r = JSON.parse(String(text).trim().split("\n").pop()); } catch (e) { }
            var c = lane.cb;
            lane.cb = null;
            lane.busy = false;
            try { if (c) c(r); else if (!r.ok && r.error) win.say(r.error); } catch (e2) { console.warn("[Mail] " + e2); }
            Qt.callLater(lane.pump);
        }
        Process {
            id: proc
            property var input: null
            onStarted: { proc.write(proc.input !== null ? proc.input : ""); proc.stdinEnabled = false; }
            stdout: StdioCollector { onStreamFinished: lane.done(this.text) }
            onExited: Qt.callLater(lane.pump)
        }
    }
    Lane { id: net }
    Lane { id: reading }
    Lane { id: local }

    // ══ START / ACCOUNTS ════════════════════════════════════════════════════════════════════════
    function firstOpen() {
        if (win.started) return;
        win.started = true;
        local.run(["prefs"], function (r) { if (r.ok) { win.prefs = Object.assign({}, win.prefs, r.prefs); win.keyring = r.keyring; } });
        local.run(["presets"], function (r) { if (r.ok) win.presets = r.presets; });
        win.loadAccounts(true);
        win.loadDrafts();
        local.run(["contacts"], function (r) { if (r.ok) win.contacts = r.contacts; });
    }
    function loadAccounts(pick) {
        local.run(["accounts"], function (r) {
            if (!r.ok) return;
            win.accounts = r.accounts || [];
            if (!win.accounts.length) { win.acctId = ""; win.msgs = []; if (win.sheet === "") win.sheet = "setup"; return; }
            if (pick || !win.curAcct) { win.acctId = win.accounts[0].id; win.folder = "INBOX"; }
            for (var i = 0; i < win.accounts.length; i++) win.loadFolders(win.accounts[i].id);
            win.openFolder(win.acctId, win.folder);
        });
    }
    function loadFolders(aid) {
        net.run(["folders", aid], function (r) {
            if (!r.ok) { if (aid === win.acctId) win.listError = r.error; return; }
            var f = Object.assign({}, win.folders);
            f[aid] = r.folders;
            win.folders = f;
        });
    }
    function loadDrafts() { local.run(["drafts"], function (r) { if (r.ok) win.drafts = r.drafts; }); }
    function setPref(k, v) {
        var p = Object.assign({}, win.prefs); p[k] = v; win.prefs = p;
        var o = {}; o[k] = v;
        local.run(["setprefs", JSON.stringify(o)], function () { });
    }

    // ══ FOLDERS AND THE LIST ════════════════════════════════════════════════════════════════════
    function openFolder(aid, name) {
        win.acctId = aid;
        win.folder = name;
        win.sel = ({}); win.curKey = ""; win.body = null; win.bodyError = ""; win.anchorIdx = -1;
        win.serverResults = false; win.listError = "";
        searchField.text = ""; win.query = "";
        if (name === "@drafts") { win.msgs = []; win.loadDrafts(); return; }
        if (name === "@all") { win.loadAll(); return; }
        local.run(["list", aid, name], function (r) { if (r.ok && aid === win.acctId && name === win.folder) win.msgs = win.tag(r.messages, aid, name); });
        win.sync();
    }
    function tag(rows, aid, name) { return (rows || []).map(function (m) { m.acct = aid; m.folder = name; return m; }); }
    function loadAll() {
        var all = [], left = win.accounts.length;
        win.accounts.forEach(function (a) {
            local.run(["list", a.id, "INBOX"], function (r) {
                if (r.ok) all = all.concat(win.tag(r.messages, a.id, "INBOX"));
                if (--left === 0 && win.folder === "@all") { all.sort(function (x, y) { return y.date - x.date; }); win.msgs = all; }
            });
            net.run(["sync", a.id, "INBOX"], function () { });
        });
    }
    function sync() {
        if (!win.curAcct || win.folder.charAt(0) === "@") { if (win.folder === "@all") win.loadAll(); return; }
        var aid = win.acctId, name = win.folder;
        win.syncing = true;
        net.run(["sync", aid, name], function (r) {
            win.syncing = false;
            if (aid !== win.acctId || name !== win.folder) return;
            if (!r.ok) { win.listError = r.error || qsTr("Couldn't reach the mail server."); return; }
            win.listError = "";
            win.syncedAt = Date.now();
            if (!win.serverResults) win.msgs = win.tag(r.messages, aid, name);
            win.loadFolders(aid);
        });
    }
    function checkAll() {
        if (!win.accounts.length) { win.sheet = "setup"; return; }
        win.sync();
        for (var i = 0; i < win.accounts.length; i++) if (win.accounts[i].id !== win.acctId) win.loadFolders(win.accounts[i].id);
    }
    // what the list shows: filter + local search + conversations
    readonly property var shown: {
        var q = win.query.trim().toLowerCase(), f = win.filter, out = [], src = win.folder === "@drafts" ? win.draftRows() : win.msgs;
        var threads = {}, seenThread = {};
        if (win.prefs.threads && win.folder !== "@drafts") for (var t = 0; t < src.length; t++) { var k0 = src[t].thread || src[t].mid; threads[k0] = (threads[k0] || 0) + 1; }
        for (var i = 0; i < src.length; i++) {
            var m = src[i];
            if (f === "unread" && m.seen) continue;
            if (f === "starred" && !m.flagged) continue;
            if (f === "files" && !m.attach) continue;
            if (q.length && !win.serverResults && String(m.subject + " " + win.who(m.from) + " " + (m.from ? m.from.email : "") + " " + (m.snippet || "") + " " + win.whoList(m.to)).toLowerCase().indexOf(q) < 0) continue;
            var tk = m.thread || m.mid;
            if (win.prefs.threads && win.folder !== "@drafts" && tk) { if (seenThread[tk]) continue; seenThread[tk] = true; }
            out.push(Object.assign({ group: win.groupOf(m.date), count: win.prefs.threads ? (threads[tk] || 1) : 1 }, m));
        }
        return out;
    }
    function draftRows() {
        return win.drafts.map(function (d) {
            return { uid: d.id, draftId: d.id, subject: d.subject || qsTr("(no subject)"), from: { name: qsTr("To: %1").arg(d.to || "—"), email: "" },
                     date: d.mtime || 0, seen: true, flagged: false, attach: (d.attachments || []).length > 0, snippet: String(d.text || "").substring(0, 140), acct: d.account, folder: "@drafts" };
        });
    }
    readonly property var curMsg: { for (var i = 0; i < win.shown.length; i++) if (win.keyOf(win.shown[i]) === win.curKey) return win.shown[i]; return null; }
    readonly property var selRows: { var a = []; for (var i = 0; i < win.shown.length; i++) if (win.sel[win.keyOf(win.shown[i])]) a.push(win.shown[i]); return a; }
    readonly property var targets: win.selRows.length ? win.selRows : (win.curMsg ? [win.curMsg] : [])
    readonly property int unreadHere: { var n = 0; for (var i = 0; i < win.msgs.length; i++) if (!win.msgs[i].seen) n++; return n; }
    function threadOf(m) {
        if (!m) return [];
        var tk = m.thread || m.mid, out = [];
        for (var i = 0; i < win.msgs.length; i++) if ((win.msgs[i].thread || win.msgs[i].mid) === tk) out.push(win.msgs[i]);
        out.sort(function (a, b) { return a.date - b.date; });
        return out;
    }
    function selectAt(i, mods) {
        if (i < 0 || i >= win.shown.length) return;
        var m = win.shown[i], k = win.keyOf(m);
        if (mods & Qt.ControlModifier) {
            var s = Object.assign({}, win.sel);
            if (s[k]) delete s[k]; else s[k] = true;
            if (win.curKey && !Object.keys(win.sel).length) s[win.curKey] = true;
            win.sel = s; win.anchorIdx = i;
            return;
        }
        if ((mods & Qt.ShiftModifier) && win.anchorIdx >= 0) {
            var s2 = {}, a = Math.min(win.anchorIdx, i), b = Math.max(win.anchorIdx, i);
            for (var j = a; j <= b; j++) s2[win.keyOf(win.shown[j])] = true;
            win.sel = s2;
            return;
        }
        win.sel = ({});
        win.anchorIdx = i;
        win.openMsg(m);
        list.positionViewAtIndex(i, ListView.Contain);
    }
    function openMsg(m) {
        win.curKey = win.keyOf(m);
        if (m.folder === "@drafts") { win.body = null; win.editDraft(m.draftId); return; }
        win.showRemote = win.prefs.remote === "show";
        win.original = false;
        win.loadBody(m);
    }
    function loadBody(m) {
        win.bodyLoading = true;
        win.bodyError = "";
        var k = win.keyOf(m);
        reading.run(["body", m.acct, m.folder, String(m.uid), win.showRemote ? "1" : "0"], function (r) {
            if (win.curKey !== k) return;
            win.bodyLoading = false;
            if (!r.ok) { win.body = null; win.bodyError = r.error || qsTr("That message couldn't be opened."); return; }
            r.acct = m.acct; r.folderName = m.folder;
            win.body = r;
            if (!m.seen && win.prefs.markRead >= 0) readT.restart();
            if (r.text && !m.snippet) win.patch([m], function (x) { x.snippet = r.text.replace(/\s+/g, " ").substring(0, 160); });
        });
    }
    Timer { id: readT; interval: Math.max(1, win.prefs.markRead * 1000); onTriggered: { var m = win.curMsg; if (m && !m.seen) win.flag([m], "seen", true, true); } }

    // ══ ACTIONS ═════════════════════════════════════════════════════════════════════════════════
    function patch(rows, fn) {
        var keys = {};
        rows.forEach(function (m) { keys[win.keyOf(m)] = true; });
        win.msgs = win.msgs.map(function (m) { if (keys[win.keyOf(m)]) { var c = Object.assign({}, m); fn(c); return c; } return m; });
    }
    function drop(rows) {
        var keys = {};
        rows.forEach(function (m) { keys[win.keyOf(m)] = true; });
        var idx = -1;
        for (var i = 0; i < win.shown.length; i++) if (keys[win.keyOf(win.shown[i])]) { idx = i; break; }
        win.msgs = win.msgs.filter(function (m) { return !keys[win.keyOf(m)]; });
        win.sel = ({});
        if (keys[win.curKey]) {
            win.curKey = ""; win.body = null;
            if (idx >= 0 && win.shown.length) Qt.callLater(function () { win.selectAt(Math.min(idx, win.shown.length - 1), 0); });
        }
    }
    function byAcctFolder(rows) {
        var g = {};
        rows.forEach(function (m) { var k = m.acct + "\u0001" + m.folder; (g[k] = g[k] || []).push(m); });
        return g;
    }
    function flag(rows, which, on, quiet) {
        rows = rows.filter(function (m) { return m.folder !== "@drafts"; });
        if (!rows.length) return;
        win.patch(rows, function (m) { m[which] = on; });
        var g = win.byAcctFolder(rows);
        Object.keys(g).forEach(function (k) {
            var p = k.split("\u0001");
            net.run(["flag", p[0], p[1], g[k].map(function (m) { return m.uid; }).join(","), on ? "+" : "-", which], function (r) {
                if (!r.ok) { win.say(r.error); win.patch(g[k], function (m) { m[which] = !on; }); }
                else if (which === "seen") win.loadFolders(p[0]);
            });
        });
        if (!quiet) win.say(which === "seen" ? (on ? qsTr("Marked as read") : qsTr("Marked as unread")) : (on ? qsTr("Starred") : qsTr("Star removed")));
    }
    function toggleRead() { var t = win.targets; if (t.length) win.flag(t, "seen", !t[0].seen, false); }
    function toggleStar() { var t = win.targets; if (t.length) win.flag(t, "flagged", !t[0].flagged, false); }
    function move(rows, dest, verb) {
        rows = rows.filter(function (m) { return m.folder !== "@drafts" && m.folder !== dest; });
        if (!rows.length || !dest) return;
        var g = win.byAcctFolder(rows);
        win.drop(rows);
        Object.keys(g).forEach(function (k) {
            var p = k.split("\u0001");
            net.run(["move", p[0], p[1], g[k].map(function (m) { return m.uid; }).join(","), dest], function (r) {
                if (!r.ok) { win.say(r.error); win.sync(); return; }
                win.loadFolders(p[0]);
            });
        });
        win.say(verb || (rows.length === 1 ? qsTr("Moved to %1").arg(dest) : qsTr("%1 messages moved to %2").arg(rows.length).arg(dest)));
    }
    function useFolder(aid, use) { var fl = win.folders[aid] || []; for (var i = 0; i < fl.length; i++) if (fl[i].use === use) return fl[i].name; return ""; }
    function archive() {
        var t = win.targets;
        if (!t.length) return;
        var dest = win.useFolder(t[0].acct, "archive") || win.useFolder(t[0].acct, "all");
        if (!dest) { win.say(qsTr("This account has no Archive folder. Use Move instead.")); return; }
        win.move(t, dest, t.length === 1 ? qsTr("Archived") : qsTr("%1 messages archived").arg(t.length));
    }
    function junk() {
        var t = win.targets;
        if (!t.length) return;
        var dest = win.useFolder(t[0].acct, "junk");
        if (!dest) { win.say(qsTr("This account has no Junk folder.")); return; }
        win.move(t, dest, qsTr("Moved to Junk"));
    }
    function trash() {
        var t = win.targets;
        if (!t.length) return;
        if (win.folder === "@drafts") {
            ask.show({ title: qsTr("Delete this draft?"), body: qsTr("The unsent message will be gone."), choices: [{ id: "del", label: qsTr("Delete draft") }], defaultId: "del" }, function (id) {
                if (id !== "del") return;
                t.forEach(function (m) { local.run(["dropdraft", m.draftId], function () { }); });
                win.drafts = win.drafts.filter(function (d) { return !t.some(function (m) { return m.draftId === d.id; }); });
                win.curKey = "";
            });
            return;
        }
        var forever = win.folderUse === "trash" || !win.useFolder(t[0].acct, "trash");
        var go = function () {
            var g = win.byAcctFolder(t);
            win.drop(t);
            Object.keys(g).forEach(function (k) {
                var p = k.split("\u0001");
                net.run(["trash", p[0], p[1], g[k].map(function (m) { return m.uid; }).join(",")], function (r) { if (!r.ok) { win.say(r.error); win.sync(); } else win.loadFolders(p[0]); });
            });
            win.say(forever ? (t.length === 1 ? qsTr("Deleted for good") : qsTr("%1 messages deleted for good").arg(t.length)) : (t.length === 1 ? qsTr("Moved to Trash") : qsTr("%1 messages moved to Trash").arg(t.length)));
        };
        if (!forever) { go(); return; }
        ask.show({ title: t.length === 1 ? qsTr("Delete this message for good?") : qsTr("Delete %1 messages for good?").arg(t.length),
                   body: qsTr("They are in Trash already, so they will be removed from the server and can't be brought back."),
                   choices: [{ id: "del", label: qsTr("Delete for good") }], defaultId: "del" }, function (id) { if (id === "del") go(); });
    }
    function moveMenuRows(rows) {
        if (!rows.length) return [];
        var aid = rows[0].acct, fl = win.folders[aid] || [], out = [];
        fl.forEach(function (f) {
            if (f.name === rows[0].folder) return;
            out.push({ label: (f.depth ? "    ".repeat(f.depth) : "") + f.label, icon: win.folderGlyph(f.use), action: function () { win.move(rows, f.name); } });
        });
        return out;
    }
    function folderGlyph(use) { return ({ inbox: "mail", drafts: "pen", sent: "next", archive: "box", junk: "warn", trash: "trash", all: "layers", flagged: "star", localdrafts: "pen" })[use] || "folder"; }
    function serverSearch() {
        var q = win.query.trim();
        if (!q.length || !win.curAcct || win.folder.charAt(0) === "@") return;
        win.syncing = true;
        var aid = win.acctId, name = win.folder;
        net.run(["search", aid, name, q], function (r) {
            win.syncing = false;
            if (!r.ok) { win.say(r.error); return; }
            win.serverResults = true;
            win.msgs = win.tag(r.messages, aid, name);
            win.say(r.messages.length === 1 ? qsTr("1 message on the server matches") : qsTr("%1 messages on the server match").arg(r.messages.length));
        });
    }
    function clearSearch() { searchField.text = ""; win.query = ""; if (win.serverResults) { win.serverResults = false; win.openFolder(win.acctId, win.folder); } }
    function openAttachment(a, save) {
        var b = win.body;
        if (!b) return;
        if (save) {
            local.run(["picksave", a.name], function (p) {
                if (!p.ok) { if (p.error) win.say(p.error); return; }
                reading.run(["att", b.acct, b.folderName, String(b.uid), String(a.n), p.path], function (r) { win.say(r.ok ? qsTr("Saved “%1”").arg(r.name) : r.error); });
            });
            return;
        }
        reading.run(["att", b.acct, b.folderName, String(b.uid), String(a.n), "-"], function (r) {
            if (!r.ok) { win.say(r.error); return; }
            Quickshell.execDetached(["xdg-open", r.path]);
            win.say(qsTr("Opening “%1”").arg(r.name));
        });
    }
    function saveAllAttachments() {
        var b = win.body;
        if (!b || !b.attachments.length) return;
        local.run(["picksave", b.attachments[0].name], function (p) {
            if (!p.ok) return;
            var dir = p.path.substring(0, p.path.lastIndexOf("/"));
            b.attachments.forEach(function (a) { reading.run(["att", b.acct, b.folderName, String(b.uid), String(a.n), dir], function () { }); });
            win.say(qsTr("Saved %1 attachments to %2").arg(b.attachments.length).arg(dir));
        });
    }
    function printMsg() {
        var b = win.body;
        if (!b) return;
        var head = qsTr("From: %1").arg(win.addrList([b.from])) + "\n" + qsTr("To: %1").arg(win.addrList(b.to)) + (b.cc.length ? "\n" + qsTr("Cc: %1").arg(win.addrList(b.cc)) : "")
                 + "\n" + qsTr("Date: %1").arg(Qt.formatDateTime(new Date(b.date * 1000), "ddd d MMM yyyy, hh:mm")) + "\n" + qsTr("Subject: %1").arg(b.subject) + "\n\n";
        prn.open({ kind: "text", title: b.subject || qsTr("Message"), text: head + (b.text || ""), markdown: false });
    }
    function openLink(l) {
        if (/^mailto:/i.test(l)) { win.compose({ to: decodeURIComponent(l.substring(7).split("?")[0]) }); return; }
        if (!/^https?:/i.test(l)) return;
        Quickshell.execDetached(["xdg-open", l]);
    }

    // ══ COMPOSE ═════════════════════════════════════════════════════════════════════════════════
    function signatureFor(aid) { var a = win.acctById(aid); return a && a.signature ? "\n\n-- \n" + a.signature : ""; }
    function compose(seed) {
        if (!win.accounts.length) { win.sheet = "setup"; win.say(qsTr("Set up an account first.")); return; }
        var aid = (seed && seed.account) || win.acctId || win.accounts[0].id;
        win.draft = Object.assign({ id: "", account: aid, to: "", cc: "", bcc: "", subject: "", text: win.signatureFor(aid), attachments: [], inReplyTo: "", references: "", replyTo: 0, replyFolder: "" }, seed || {});
        win.showCc = !!(win.draft.cc || win.draft.bcc);
        local.run(["contacts"], function (r) { if (r.ok) win.contacts = r.contacts; });   // addresses seen since the last sync
        win.sendError = "";
        win.composeOn = true;
        cTo.text = win.draft.to; cCc.text = win.draft.cc; cBcc.text = win.draft.bcc; cSubj.text = win.draft.subject; cBody.text = win.draft.text;
        Qt.callLater(function () { if (!win.draft.to.length) cTo.focusField(); else { cBody.forceActiveFocus(); cBody.cursorPosition = seed && seed.caretTop ? 0 : cBody.length; } });
    }
    function quoteOf(b) {
        var head = qsTr("On %1, %2 wrote:").arg(Qt.formatDateTime(new Date(b.date * 1000), "d MMM yyyy, hh:mm")).arg(win.who(b.from));
        return "\n\n" + head + "\n" + String(b.text || "").split("\n").map(function (l) { return "> " + l; }).join("\n");
    }
    function reply(all) {
        var b = win.body;
        if (!b) return;
        var a = win.acctById(b.acct), me = a ? a.email.toLowerCase() : "";
        var to = win.addrList(b.replyTo && b.replyTo.length ? b.replyTo : [b.from]);
        var cc = "";
        if (all) {
            var rest = (b.to || []).concat(b.cc || []).filter(function (x) { return x.email.toLowerCase() !== me && x.email.toLowerCase() !== (b.from.email || "").toLowerCase(); });
            cc = win.addrList(rest);
        }
        win.compose({ account: b.acct, to: to, cc: cc, subject: /^re:/i.test(b.subject) ? b.subject : "Re: " + b.subject,
                      text: win.signatureFor(b.acct) + win.quoteOf(b), inReplyTo: b.mid, references: b.references, replyTo: b.uid, replyFolder: b.folderName, caretTop: true });
    }
    function forward() {
        var b = win.body;
        if (!b) return;
        var head = "\n\n" + qsTr("---------- Forwarded message ----------") + "\n" + qsTr("From: %1").arg(win.addrList([b.from])) + "\n" + qsTr("Date: %1").arg(Qt.formatDateTime(new Date(b.date * 1000), "d MMM yyyy, hh:mm")) + "\n" + qsTr("Subject: %1").arg(b.subject) + "\n" + qsTr("To: %1").arg(win.addrList(b.to)) + "\n\n" + (b.text || "");
        var fwd = /^fwd?:/i.test(b.subject) ? b.subject : "Fwd: " + b.subject;
        win.compose({ account: b.acct, subject: fwd, text: win.signatureFor(b.acct) + head });
        if (b.attachments.length) {
            // the attachments travel too: fetched to private temp copies first
            b.attachments.forEach(function (a) {
                reading.run(["att", b.acct, b.folderName, String(b.uid), String(a.n), "-"], function (r) { if (r.ok) win.addAttachments([r.path]); });
            });
        }
    }
    function readCompose() {
        var d = Object.assign({}, win.draft);
        d.to = cTo.text; d.cc = cCc.text; d.bcc = cBcc.text; d.subject = cSubj.text; d.text = cBody.text;
        return d;
    }
    function saveDraftNow() {
        if (!win.composeOn) return;
        var d = win.readCompose();
        if (!d.to.trim().length && !d.subject.trim().length && d.text.trim() === win.signatureFor(d.account).trim()) return;
        local.run(["savedraft", JSON.stringify(d)], function (r) { if (r.ok) { var x = Object.assign({}, win.draft); x.id = r.id; win.draft = x; win.loadDrafts(); } });
    }
    Timer { id: draftT; interval: 2000; onTriggered: win.saveDraftNow() }
    function composeEdited() { draftT.restart(); }
    function editDraft(id) {
        var d = null;
        for (var i = 0; i < win.drafts.length; i++) if (win.drafts[i].id === id) d = win.drafts[i];
        if (d) win.compose(d);
    }
    function addAttachments(paths) {
        var d = Object.assign({}, win.draft);
        d.attachments = (d.attachments || []).concat(paths.filter(function (p) { return (d.attachments || []).indexOf(p) < 0; }));
        win.draft = d;
        win.composeEdited();
    }
    function pickAttachments() {
        local.run(["pickatt"], function (r) { if (r.ok) win.addAttachments(r.paths || [r.path]); else if (r.error) win.say(r.error); });
    }
    function discardCompose() {
        var d = win.readCompose();
        var empty = !d.to.trim().length && !d.subject.trim().length && d.text.trim() === win.signatureFor(d.account).trim();
        var done = function () { if (win.draft.id) local.run(["dropdraft", win.draft.id], function () { win.loadDrafts(); }); win.composeOn = false; draftT.stop(); };
        if (empty) { done(); return; }
        ask.show({ title: qsTr("Discard this message?"), body: qsTr("What you wrote will be gone. Close it instead to keep it in Drafts."),
                   choices: [{ id: "keep", label: qsTr("Keep in Drafts") }, { id: "drop", label: qsTr("Discard") }], defaultId: "keep" }, function (id) {
            if (id === "drop") done();
            else if (id === "keep") { win.saveDraftNow(); win.composeOn = false; win.say(qsTr("Saved in Drafts")); }
        });
    }
    function send() {
        var d = win.readCompose();
        if (!d.to.trim().length && !d.cc.trim().length && !d.bcc.trim().length) { win.sendError = qsTr("Add someone to send it to."); cTo.focusField(); return; }
        var bad = (d.to + "," + d.cc + "," + d.bcc).split(/[,;]/).map(function (x) { var m = /<([^>]+)>/.exec(x); return (m ? m[1] : x).trim(); }).filter(function (x) { return x.length && !/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(x) && !/@localhost$/.test(x); });
        if (bad.length) { win.sendError = qsTr("“%1” isn't an email address.").arg(bad[0]); return; }
        if (!d.subject.trim().length && !win.sendError.length) { win.sendError = qsTr("There's no subject. Press Send again to send it anyway."); return; }
        win.sendError = "";
        d.draft = win.draft.id || "";
        win.saveDraftNow();
        win.pendingSend = d;
        win.composeOn = false;
        draftT.stop();
        win.undoLeft = 5;
        undoT.restart();
    }
    Timer {
        id: undoT
        interval: 1000
        repeat: true
        onTriggered: {
            win.undoLeft--;
            if (win.undoLeft > 0) return;
            undoT.stop();
            var d = win.pendingSend;
            win.pendingSend = null;
            if (!d) return;
            net.run(["send", d.account, JSON.stringify(d)], function (r) {
                if (r.ok) {
                    win.say(r.savedIn ? qsTr("Sent. A copy is in %1.").arg(r.savedIn) : qsTr("Sent."));
                    if (d.replyTo && win.curMsg && win.curMsg.uid === d.replyTo) win.patch([win.curMsg], function (m) { m.answered = true; });
                    win.loadDrafts();
                    if (win.folderUse === "sent") win.sync();
                } else {
                    win.say(qsTr("Not sent: %1 It is waiting in Drafts.").arg(r.error));
                    win.loadDrafts();
                }
            });
        }
    }
    function undoSend() {
        undoT.stop();
        var d = win.pendingSend;
        win.pendingSend = null;
        win.undoLeft = 0;
        if (d) { win.compose(d); win.say(qsTr("Not sent. You can keep writing.")); }
    }

    // ══ BACKGROUND CHECK ════════════════════════════════════════════════════════════════════════
    Timer {
        id: checkT
        interval: Math.max(1, win.prefs.checkEvery) * 60000
        running: win.started && win.prefs.checkEvery > 0 && win.accounts.length > 0
        repeat: true
        onTriggered: net.run(["check"], function (r) {
            if (!r.ok) return;
            if (r.new.length && win.prefs.notify) {
                var n = r.new[0];
                var title = r.new.length === 1 ? qsTr("New mail from %1").arg(win.who(n.from)) : qsTr("%1 new messages").arg(r.new.length);
                Quickshell.execDetached(["notify-send", "-a", "Mail", "-i", "mail-unread", title, r.new.length === 1 ? n.subject : r.new.map(function (x) { return win.who(x.from); }).join(", ")]);
            }
            if (r.new.length && Bus.mailOpen) win.sync();
        })
    }

    // ══ KEYS ════════════════════════════════════════════════════════════════════════════════════
    function onKey(k, mods, txt) {
        var ctrl = (mods & Qt.ControlModifier) !== 0, shift = (mods & Qt.ShiftModifier) !== 0;
        if (win.composeOn) {
            if (ctrl && (k === Qt.Key_Return || k === Qt.Key_Enter)) { win.send(); return true; }
            if (k === Qt.Key_Escape) { win.saveDraftNow(); win.composeOn = false; win.say(qsTr("Saved in Drafts")); return true; }
            if (ctrl && k === Qt.Key_S) { win.saveDraftNow(); win.say(qsTr("Draft saved")); return true; }
            return false;
        }
        if (ctrl && k === Qt.Key_N) { win.compose(null); return true; }
        if (ctrl && shift && k === Qt.Key_R) { win.reply(true); return true; }
        if (ctrl && k === Qt.Key_R) { win.reply(false); return true; }
        if (ctrl && shift && k === Qt.Key_F) { win.forward(); return true; }
        if (ctrl && k === Qt.Key_F) { searchField.focusField(); searchField.inputItem.selectAll(); return true; }
        if (ctrl && k === Qt.Key_U) { win.toggleRead(); return true; }
        if (ctrl && k === Qt.Key_P) { win.printMsg(); return true; }
        if (ctrl && k === Qt.Key_A && !searchField.editing) { var s = {}; win.shown.forEach(function (m) { s[win.keyOf(m)] = true; }); win.sel = s; return true; }
        if (k === Qt.Key_F5) { win.checkAll(); return true; }
        if (k === Qt.Key_Delete) { win.trash(); return true; }
        if (searchField.editing) return false;
        if (k === Qt.Key_Down || k === Qt.Key_J) { win.selectAt(Math.min(win.shown.length - 1, win.curIndex() + 1), shift ? Qt.ShiftModifier : 0); return true; }
        if (k === Qt.Key_Up || k === Qt.Key_K) { win.selectAt(Math.max(0, win.curIndex() - 1), shift ? Qt.ShiftModifier : 0); return true; }
        if (k === Qt.Key_Home) { win.selectAt(0, 0); return true; }
        if (k === Qt.Key_End) { win.selectAt(win.shown.length - 1, 0); return true; }
        if (k === Qt.Key_S && !ctrl) { win.toggleStar(); return true; }
        if (k === Qt.Key_E && !ctrl) { win.archive(); return true; }
        if (k === Qt.Key_R && !ctrl) { win.reply(shift); return true; }
        if (k === Qt.Key_Slash) { searchField.focusField(); return true; }
        if (k === Qt.Key_Escape) { if (Object.keys(win.sel).length) { win.sel = ({}); return true; } if (win.query.length) { win.clearSearch(); return true; } return false; }
        return false;
    }
    function curIndex() { for (var i = 0; i < win.shown.length; i++) if (win.keyOf(win.shown[i]) === win.curKey) return i; return -1; }
    function takeKeys() { keyHost.forceActiveFocus(); }

    function menuAt(item, title, rows) { var g = item.mapToItem(null, 0, item.height); Menu.openAtPointer(rows, null, title || "", win.x + g.x, win.y + g.y); }
    function msgMenu(m) {
        var rows = win.selRows.length > 1 && win.sel[win.keyOf(m)] ? win.selRows : [m];
        var one = rows.length === 1;
        return [
            { label: qsTr("Reply"), icon: "prev", hint: "Ctrl+R", enabled: one && m.folder !== "@drafts", action: function () { win.openMsg(m); replyAfter.all = false; replyAfter.restart(); } },
            { label: qsTr("Reply all"), icon: "prev", hint: "Ctrl+Shift+R", enabled: one && m.folder !== "@drafts", action: function () { win.openMsg(m); replyAfter.all = true; replyAfter.restart(); } },
            { separator: true },
            { label: rows[0].seen ? qsTr("Mark as unread") : qsTr("Mark as read"), icon: "mail", hint: "Ctrl+U", enabled: m.folder !== "@drafts", action: function () { win.flag(rows, "seen", !rows[0].seen, false); } },
            { label: rows[0].flagged ? qsTr("Remove star") : qsTr("Star"), icon: "star", hint: "S", enabled: m.folder !== "@drafts", action: function () { win.flag(rows, "flagged", !rows[0].flagged, false); } },
            { label: qsTr("Archive"), icon: "box", hint: "E", enabled: m.folder !== "@drafts" && !!(win.useFolder(m.acct, "archive") || win.useFolder(m.acct, "all")), action: function () { win.sel = ({}); win.move(rows, win.useFolder(m.acct, "archive") || win.useFolder(m.acct, "all"), qsTr("Archived")); } },
            { label: qsTr("Move to"), icon: "folder", enabled: m.folder !== "@drafts", items: win.moveMenuRows(rows) },
            { label: qsTr("Junk"), icon: "warn", enabled: m.folder !== "@drafts" && !!win.useFolder(m.acct, "junk") && win.folderUse !== "junk", action: function () { win.move(rows, win.useFolder(m.acct, "junk"), qsTr("Moved to Junk")); } },
            { separator: true },
            { label: qsTr("Delete"), icon: "trash", hint: "Del", danger: true, confirm: false, why: "recoverable", action: function () { var s = {}; rows.forEach(function (x) { s[win.keyOf(x)] = true; }); win.sel = rows.length > 1 ? s : ({}); if (rows.length === 1) win.curKey = win.keyOf(m); win.trash(); } }
        ];
    }
    Timer { id: replyAfter; property bool all: false; interval: 600; onTriggered: if (win.body) win.reply(replyAfter.all) }
    function moreRows() {
        return [
            { label: qsTr("Add an account…"), icon: "plus", action: function () { setup.reset(); win.sheet = "setup"; } },
            { label: qsTr("Account settings…"), icon: "user", enabled: !!win.curAcct, action: function () { acctSheet.load(); win.sheet = "account"; } },
            { label: qsTr("Mail preferences…"), icon: "gear", action: function () { win.sheet = "prefs"; } },
            { separator: true },
            { label: qsTr("Check for new mail"), icon: "refresh", hint: "F5", action: function () { win.checkAll(); } },
            { label: qsTr("Print this message…"), icon: "printer", hint: "Ctrl+P", enabled: !!win.body, action: function () { win.printMsg(); } },
            { label: qsTr("Mark all here as read"), icon: "check", enabled: win.unreadHere > 0, action: function () { win.flag(win.msgs.filter(function (m) { return !m.seen; }), "seen", true, false); } },
            { label: win.prefs.threads ? qsTr("Show every message on its own") : qsTr("Group conversations"), icon: "layers", action: function () { win.setPref("threads", !win.prefs.threads); } },
            { separator: true },
            { label: qsTr("Open Thunderbird"), icon: "mail", action: function () { Quickshell.execDetached(["sh", "-c", "command -v thunderbird >/dev/null && exec thunderbird"]); } }
        ];
    }

    // ══ IPC ═════════════════════════════════════════════════════════════════════════════════════
    // opened from the Start menu, the taskbar or a file (not only over IPC): read the saved state the first time
    Connections {
        target: Bus
        function onMailOpenChanged() { if (Bus.mailOpen) win.firstOpen(); }
    }
    IpcHandler {
        target: "mail"
        function ready(): string { return "ready"; }
        function engage(): string { Bus.mailOpen = true; win.firstOpen(); return "mail"; }
        function dismiss(): string { Bus.mailOpen = false; return "hidden"; }
        function reload(): string { win.started = true; win.loadAccounts(true); return "reloading"; }
        function compose(to: string): string { Bus.mailOpen = true; win.firstOpen(); win.compose(to.length ? { to: to } : null); return "compose"; }
        function folder(name: string): string { if (!win.curAcct && name.charAt(0) !== "@") return "no account"; win.openFolder(win.acctId, name); return win.folder; }
        function select(i: int): string { win.selectAt(i, 0); return win.curKey; }
        function setfilter(f: string): string { win.filter = f; return String(win.shown.length); }
        function search(q: string): string { searchField.text = q; win.query = q; return String(win.shown.length); }
        function setsheet(s: string): string { win.sheet = s === "none" ? "" : s; return win.sheet; }
        function setpref(k: string, v: string): string { var val = v === "true" ? true : v === "false" ? false : isNaN(Number(v)) ? v : Number(v); win.setPref(k, val); return JSON.stringify(win.prefs); }
        function key(name: string, mods: string): string {
            var map = { "N": Qt.Key_N, "R": Qt.Key_R, "F": Qt.Key_F, "U": Qt.Key_U, "S": Qt.Key_S, "E": Qt.Key_E, "Delete": Qt.Key_Delete, "Down": Qt.Key_Down, "Up": Qt.Key_Up,
                        "F5": Qt.Key_F5, "Escape": Qt.Key_Escape, "Return": Qt.Key_Return, "A": Qt.Key_A };
            if (map[name] === undefined) return "unknown key";
            var m = (mods.indexOf("ctrl") >= 0 ? Qt.ControlModifier : 0) | (mods.indexOf("shift") >= 0 ? Qt.ShiftModifier : 0);
            return win.onKey(map[name], m, "") ? "handled" : "not handled";
        }
        function answer(id: string): string { if (!ask.shown) return "no question"; ask.chosen(id); return "answered " + id; }
        function state(): string {
            return JSON.stringify({ open: Bus.mailOpen, accounts: win.accounts.map(function (a) { return a.email + "|" + a.secretIn; }), acct: win.acctId, folder: win.folder,
                                    folders: (win.folders[win.acctId] || []).map(function (f) { return f.label + ":" + f.use + ":" + f.unread + "/" + f.total; }),
                                    shown: win.shown.length, msgs: win.msgs.length, cur: win.curMsg ? win.curMsg.subject : "", sel: win.selRows.length, filter: win.filter,
                                    body: win.body ? { subject: win.body.subject, blocked: win.body.blocked, atts: win.body.attachments.length, remote: win.showRemote, original: win.original } : null,
                                    bodyError: win.bodyError, listError: win.listError, syncing: win.syncing, sheet: win.sheet, compose: win.composeOn,
                                    draft: win.composeOn ? win.readCompose() : null, drafts: win.drafts.length, undo: win.undoLeft, sendError: win.sendError,
                                    notice: win.notice, ask: ask.shown, prefs: win.prefs, setup: setup.state() });
        }
        function menu(which: string): string {
            var rows = which === "msg" && win.curMsg ? win.msgMenu(win.curMsg) : win.moreRows(), out = [];
            for (var i = 0; i < rows.length; i++) if (rows[i].enabled !== false) out.push(rows[i].separator ? "|" : String(rows[i].label) + (rows[i].items ? " >" : ""));
            return out.join(" / ");
        }
    }

    // ══ VIEW ════════════════════════════════════════════════════════════════════════════════════
    component Tool: AppGhost {
        id: tool
        property string tip: ""
        property string keys: ""
        compact: true
        HoverHandler { id: toolHov }
        KitTip { hovered: toolHov.hovered; text: tool.tip; kbd: tool.keys }
    }
    component Avatar: Rectangle {
        id: av
        property string name: ""
        property string email: ""
        property real size: 36
        width: av.size; height: av.size; radius: av.size / 2
        color: Qt.rgba(win.tone(av.email).r, win.tone(av.email).g, win.tone(av.email).b, 0.22)
        border.width: Theme.hair
        border.color: win.tone(av.email)
        Text {
            anchors.centerIn: parent
            text: win.initials(av.name, av.email)
            color: Theme.text
            font.family: Theme.fUi
            font.pixelSize: Math.round(av.size * 0.38)
            font.weight: Font.DemiBold
            renderType: Theme.textCrisp
        }
    }
    component Label: Text {
        color: Theme.textMuted
        font.family: Theme.fUi
        font.pixelSize: Theme.tLabel
        renderType: Theme.textCrisp
        elide: Text.ElideRight
    }

    ColumnLayout {
        id: keyHost
        anchors.fill: parent
        spacing: Theme.s3
        focus: true
        Keys.onPressed: function (ev) { ev.accepted = win.onKey(ev.key, ev.modifiers, ev.text); }
        onVisibleChanged: if (visible) win.firstOpen()
        Component.onCompleted: if (Bus.mailOpen) win.firstOpen()

        // ── toolbar ──
        AppBar {
            id: bar
            Layout.fillWidth: true
            Tool { icon: "pen"; mark: qsTr("New"); tip: qsTr("New message"); keys: "Ctrl+N"; onTapped: win.compose(null) }
            Tool { icon: "refresh"; on: win.syncing; tip: win.syncedAt ? qsTr("Check for new mail (last %1)").arg(Qt.formatTime(new Date(win.syncedAt), "hh:mm")) : qsTr("Check for new mail"); keys: "F5"; onTapped: win.checkAll() }
            AppDiv { }
            Tool { mark: qsTr("Reply"); tip: qsTr("Reply to the sender"); keys: "Ctrl+R"; onTapped: win.reply(false) }
            Tool { mark: qsTr("Reply all"); tip: qsTr("Reply to everyone"); keys: "Ctrl+Shift+R"; onTapped: win.reply(true) }
            Tool { mark: qsTr("Forward"); tip: qsTr("Forward"); keys: "Ctrl+Shift+F"; onTapped: win.forward() }
            AppDiv { }
            Tool { icon: "box"; tip: qsTr("Archive"); keys: "E"; onTapped: win.archive() }
            Tool { icon: "trash"; tip: win.folderUse === "trash" ? qsTr("Delete for good") : qsTr("Delete"); keys: "Del"; onTapped: win.trash() }
            Tool { id: moveBtn; icon: "folder"; tip: qsTr("Move to…"); onTapped: { var r = win.moveMenuRows(win.targets); if (r.length) win.menuAt(moveBtn, qsTr("Move to"), r); } }
            Tool { icon: "mail"; on: !!win.curMsg && !win.curMsg.seen; tip: win.curMsg && !win.curMsg.seen ? qsTr("Mark as read") : qsTr("Mark as unread"); keys: "Ctrl+U"; onTapped: win.toggleRead() }
            Tool { icon: "star"; on: !!win.curMsg && win.curMsg.flagged; tip: qsTr("Star"); keys: "S"; onTapped: win.toggleStar() }
            trailing: [
                SetField {
                    id: searchField
                    Layout.preferredWidth: 240
                    placeholder: win.folder === "@drafts" ? qsTr("Search drafts") : qsTr("Search — Enter asks the server")
                    onEdited: function (t) { win.query = t; if (win.serverResults && !t.length) win.clearSearch(); }
                    onAccepted: { if (win.query.trim().length) win.serverSearch(); win.takeKeys(); }
                    Keys.onPressed: function (ev) { if (ev.key === Qt.Key_Escape) { win.clearSearch(); win.takeKeys(); ev.accepted = true; } }
                },
                Tool { id: moreBtn; icon: "more"; tip: qsTr("More"); onTapped: win.menuAt(moreBtn, qsTr("Mail"), win.moreRows()) }
            ]
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 0

            // ── the rail: accounts and folders ──
            AppRail {
                Layout.fillHeight: true
                AppNav {
                    visible: win.accounts.length > 1
                    icon: "mail"; label: qsTr("All inboxes"); current: win.folder === "@all"
                    onTapped: win.openFolder(win.acctId, "@all")
                }
                Repeater {
                    model: win.accounts
                    delegate: ColumnLayout {
                        id: acctCol
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: 0
                        AppNav { cap: acctCol.modelData.email }
                        Repeater {
                            model: win.folders[acctCol.modelData.id] || []
                            delegate: AppNav {
                                id: fnav
                                required property var modelData
                                readonly property bool isDrop: dropHere.containsDrag
                                Layout.fillWidth: true
                                icon: win.folderGlyph(fnav.modelData.use)
                                label: (fnav.modelData.depth ? "   ".repeat(fnav.modelData.depth) : "") + fnav.modelData.label
                                count: fnav.modelData.unread > 0 && fnav.modelData.use !== "trash" && fnav.modelData.use !== "sent" ? String(fnav.modelData.unread) : (fnav.modelData.use === "drafts" && fnav.modelData.total ? String(fnav.modelData.total) : "")
                                badge: fnav.modelData.use === "inbox" && fnav.modelData.unread > 0
                                current: win.acctId === acctCol.modelData.id && win.folder === fnav.modelData.name || fnav.isDrop
                                onTapped: win.openFolder(acctCol.modelData.id, fnav.modelData.name)
                                DropArea {
                                    id: dropHere
                                    anchors.fill: parent
                                    keys: ["nyxus-mail-msg"]
                                    onDropped: function (drop) {
                                        var rows = ghost.rows.filter(function (m) { return m.acct === acctCol.modelData.id; });
                                        if (!rows.length) { win.say(qsTr("Messages move within one account.")); return; }
                                        win.move(rows, fnav.modelData.name);
                                        drop.accept();
                                    }
                                }
                                TapHandler {
                                    acceptedButtons: Qt.RightButton
                                    onTapped: function (ep) {
                                        var g = fnav.mapToItem(null, ep.position.x, ep.position.y), f = fnav.modelData, aid = acctCol.modelData.id;
                                        Menu.openAtPointer([
                                            { label: qsTr("Open"), icon: win.folderGlyph(f.use), action: function () { win.openFolder(aid, f.name); } },
                                            { label: qsTr("Check this folder"), icon: "refresh", action: function () { win.openFolder(aid, f.name); } },
                                            { label: qsTr("Mark all as read"), icon: "check", enabled: f.unread > 0 && aid === win.acctId && win.folder === f.name, action: function () { win.flag(win.msgs.filter(function (m) { return !m.seen; }), "seen", true, false); } }
                                        ], null, f.label, win.x + g.x, win.y + g.y);
                                    }
                                }
                            }
                        }
                    }
                }
                AppNav { visible: win.accounts.length > 0; cap: qsTr("On this computer") }
                AppNav { visible: win.accounts.length > 0; icon: "pen"; label: qsTr("Unsent drafts"); count: win.drafts.length ? String(win.drafts.length) : ""; current: win.folder === "@drafts"; onTapped: win.openFolder(win.acctId, "@drafts") }
                AppNav { icon: "plus"; label: qsTr("Add an account…"); onTapped: { setup.reset(); win.sheet = "setup"; } }
            }

            // ── the message list ──
            Item {
                Layout.preferredWidth: Math.max(330, Math.min(440, win.width * 0.32))
                Layout.fillHeight: true
                visible: win.accounts.length > 0
                ColumnLayout {
                    anchors.fill: parent
                    anchors.leftMargin: Theme.s3
                    anchors.rightMargin: Theme.s3
                    spacing: Theme.s2
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.s2
                        Text {
                            Layout.fillWidth: true
                            text: win.serverResults ? qsTr("Server results") : win.folderLabel
                            color: Theme.text
                            font.family: Theme.fUiTitle
                            font.pixelSize: 20
                            renderType: Theme.textCrisp
                            elide: Text.ElideRight
                        }
                        Label { text: win.syncing ? qsTr("Checking…") : win.unreadHere ? qsTr("%1 unread").arg(win.unreadHere) : "" }
                    }
                    AppSeg {
                        Layout.fillWidth: true
                        small: true
                        options: [{ value: "all", label: qsTr("All") }, { value: "unread", label: qsTr("Unread") }, { value: "starred", label: qsTr("Starred") }, { value: "files", label: qsTr("Files") }]
                        value: win.filter
                        onSelected: function (v) { win.filter = v; }
                    }
                    // offline / error banner
                    Rectangle {
                        visible: win.listError.length > 0
                        Layout.fillWidth: true
                        Layout.preferredHeight: errCol.implicitHeight + Theme.s3 * 2
                        radius: Theme.r1
                        color: Theme.elevated
                        border.width: Theme.hair
                        border.color: Theme.warn
                        RowLayout {
                            id: errCol
                            anchors.fill: parent
                            anchors.margins: Theme.s3
                            spacing: Theme.s2
                            NyxIcon { name: "warn"; size: 16; color: Theme.warn }
                            Text { Layout.fillWidth: true; wrapMode: Text.WordWrap; text: win.listError + " " + qsTr("Showing what's saved on this computer."); color: Theme.text; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; renderType: Theme.textCrisp }
                            Tool { mark: qsTr("Retry"); onTapped: win.checkAll() }
                        }
                    }
                    ListView {
                        id: list
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        model: win.shown
                        boundsBehavior: Flickable.StopAtBounds
                        section.property: "group"
                        section.delegate: Item {
                            required property string section
                            width: list.width; height: 30
                            AppCap { anchors.left: parent.left; anchors.bottom: parent.bottom; anchors.bottomMargin: Theme.s1; label: parent.section }
                        }
                        delegate: Item {
                            id: row
                            required property var modelData
                            required property int index
                            readonly property string k: win.keyOf(row.modelData)
                            readonly property bool current: row.k === win.curKey
                            readonly property bool picked: !!win.sel[row.k]
                            width: list.width
                            height: 78
                            Rectangle {
                                anchors.fill: parent
                                anchors.topMargin: 1; anchors.bottomMargin: 1
                                radius: Theme.r1
                                color: row.current || row.picked ? Theme.accent : Theme.text
                                opacity: row.current ? 0.16 : row.picked ? 0.12 : rowHov.hovered ? Theme.aHover : 0
                                border.width: row.current ? Theme.hair : 0
                                border.color: Theme.tokenAccentHairline
                            }
                            Rectangle {   // unread
                                visible: !row.modelData.seen
                                x: Theme.s1; y: 16
                                width: 6; height: 6; radius: 3
                                color: Theme.accent
                            }
                            Avatar { x: Theme.s4; y: Theme.s3; size: 34; name: row.modelData.from ? row.modelData.from.name : ""; email: row.modelData.from ? row.modelData.from.email : "" }
                            ColumnLayout {
                                anchors.left: parent.left; anchors.leftMargin: Theme.s4 + 34 + Theme.s3
                                anchors.right: parent.right; anchors.rightMargin: Theme.s3
                                anchors.top: parent.top; anchors.topMargin: Theme.s2
                                spacing: 1
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: Theme.s2
                                    Text {
                                        Layout.fillWidth: true
                                        text: win.who(row.modelData.from) || qsTr("(no sender)")
                                        color: Theme.text
                                        font.family: Theme.fUi
                                        font.pixelSize: Theme.tBody
                                        font.weight: row.modelData.seen ? Font.Normal : Font.DemiBold
                                        elide: Text.ElideRight
                                        renderType: Theme.textCrisp
                                    }
                                    Rectangle {
                                        visible: row.modelData.count > 1
                                        implicitWidth: cnt.implicitWidth + 10; implicitHeight: 16; radius: 8
                                        color: Theme.elevated; border.width: Theme.hair; border.color: Theme.lookSeam
                                        Text { id: cnt; anchors.centerIn: parent; text: String(row.modelData.count); color: Theme.textMuted; font.family: Theme.fNum; font.pixelSize: Theme.tCaption; renderType: Theme.textCrisp }
                                    }
                                    NyxIcon { visible: !!row.modelData.answered; name: "prev"; size: 12; color: Theme.textDim }
                                    NyxIcon { visible: !!row.modelData.attach; name: "clip"; size: 12; color: Theme.textMuted }
                                    Text { text: win.when(row.modelData.date); color: row.modelData.seen ? Theme.textDim : Theme.accent; font.family: Theme.fNum; font.pixelSize: Theme.tCaption; renderType: Theme.textCrisp }
                                }
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: Theme.s1
                                    Text {
                                        Layout.fillWidth: true
                                        text: row.modelData.subject || qsTr("(no subject)")
                                        color: row.modelData.seen ? Theme.textMuted : Theme.text
                                        font.family: Theme.fUi
                                        font.pixelSize: Theme.tLabel
                                        font.weight: row.modelData.seen ? Font.Normal : Font.Medium
                                        elide: Text.ElideRight
                                        renderType: Theme.textCrisp
                                    }
                                    NyxIcon {
                                        name: "star"; size: 14
                                        color: row.modelData.flagged ? Theme.copper : Theme.textDim
                                        opacity: row.modelData.flagged || rowHov.hovered ? 1 : 0
                                        TapHandler { onTapped: win.flag([row.modelData], "flagged", !row.modelData.flagged, true) }
                                    }
                                }
                                Text {
                                    Layout.fillWidth: true
                                    text: row.modelData.snippet || " "
                                    color: Theme.textDim
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tCaption + 1
                                    elide: Text.ElideRight
                                    maximumLineCount: 1
                                    renderType: Theme.textCrisp
                                }
                            }
                            HoverHandler { id: rowHov }
                            DragHandler {
                                id: rowDrag
                                target: null
                                enabled: row.modelData.folder !== "@drafts"
                                onActiveChanged: {
                                    if (active) {
                                        ghost.rows = win.sel[row.k] && win.selRows.length > 1 ? win.selRows : [row.modelData];
                                        ghost.Drag.active = true;
                                    } else { ghost.Drag.drop(); ghost.Drag.active = false; }
                                }
                                onCentroidChanged: if (active) { var p = ghost.parent.mapFromItem(null, centroid.scenePosition.x, centroid.scenePosition.y); ghost.x = p.x + 8; ghost.y = p.y - ghost.height / 2; }
                            }
                            TapHandler { acceptedButtons: Qt.LeftButton; onTapped: function (ep) { win.selectAt(row.index, ep.modifiers); win.takeKeys(); } }
                            TapHandler {
                                acceptedButtons: Qt.RightButton
                                onTapped: function (ep) {
                                    if (!win.sel[row.k]) { win.sel = ({}); win.selectAt(row.index, 0); }
                                    var g = row.mapToItem(null, ep.position.x, ep.position.y);
                                    Menu.openAtPointer(win.msgMenu(row.modelData), null, row.modelData.subject || "", win.x + g.x, win.y + g.y);
                                }
                            }
                        }
                        ScrollRail { flick: list; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom }
                        // empty states
                        ColumnLayout {
                            anchors.centerIn: parent
                            width: parent.width - Theme.s6 * 2
                            visible: !win.shown.length
                            spacing: Theme.s2
                            NyxIcon { Layout.alignment: Qt.AlignHCenter; name: win.syncing ? "refresh" : win.query.length ? "search" : win.folderGlyph(win.folderUse); size: 32; color: Theme.textDim }
                            Text {
                                Layout.fillWidth: true
                                horizontalAlignment: Text.AlignHCenter
                                wrapMode: Text.WordWrap
                                color: Theme.textMuted
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tBody
                                renderType: Theme.textCrisp
                                text: win.syncing && !win.msgs.length ? qsTr("Getting your mail…")
                                    : win.query.length ? qsTr("Nothing here matches “%1”. Press Enter to ask the server.").arg(win.query)
                                    : win.filter === "unread" ? qsTr("No unread mail. Nice.")
                                    : win.filter === "starred" ? qsTr("No starred messages.")
                                    : win.filter === "files" ? qsTr("No messages with attachments.")
                                    : win.folder === "@drafts" ? qsTr("No unsent drafts.")
                                    : win.folderUse === "trash" ? qsTr("Trash is empty.")
                                    : win.folderUse === "junk" ? qsTr("No junk mail.")
                                    : qsTr("No messages in %1.").arg(win.folderLabel)
                            }
                        }
                    }
                    Label { Layout.fillWidth: true; visible: win.selRows.length > 1; text: qsTr("%1 selected — drag them onto a folder, or use the toolbar").arg(win.selRows.length); color: Theme.accent }
                }
            }

            // ── the reading pane ──
            Rectangle {
                Layout.fillWidth: true
                Layout.fillHeight: true
                radius: Theme.r2
                color: Theme.surface
                border.width: Theme.hair
                border.color: Theme.lookSeam
                clip: true
                visible: win.accounts.length > 0

                ColumnLayout {
                    anchors.centerIn: parent
                    visible: (!win.body && !win.bodyLoading) || win.selRows.length > 1
                    width: parent.width - Theme.s8 * 2
                    spacing: Theme.s3
                    NyxIcon { Layout.alignment: Qt.AlignHCenter; name: win.bodyError.length ? "warn" : "mail"; size: 40; color: win.bodyError.length ? Theme.warn : Theme.textDim }
                    Text {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        wrapMode: Text.WordWrap
                        text: win.selRows.length > 1 ? qsTr("%1 messages selected").arg(win.selRows.length) : win.bodyError.length ? win.bodyError : qsTr("Pick a message to read it here.")
                        color: Theme.textMuted
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tBody
                        renderType: Theme.textCrisp
                    }
                    Text {
                        Layout.fillWidth: true
                        visible: !win.bodyError.length && !win.selRows.length
                        horizontalAlignment: Text.AlignHCenter
                        text: qsTr("↑ ↓ move · R reply · S star · E archive · Del delete · Ctrl+N new message")
                        color: Theme.textDim
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tCaption
                        renderType: Theme.textCrisp
                    }
                }
                Text {
                    anchors.centerIn: parent
                    visible: win.bodyLoading
                    text: qsTr("Opening…")
                    color: Theme.textMuted
                    font.family: Theme.fUi
                    font.pixelSize: Theme.tBody
                    renderType: Theme.textCrisp
                }

                Flickable {
                    id: readFlick
                    visible: !!win.body && !win.bodyLoading && win.selRows.length < 2
                    anchors.fill: parent
                    anchors.margins: Theme.s6
                    contentHeight: readCol.implicitHeight + Theme.s6
                    boundsBehavior: Flickable.StopAtBounds
                    clip: true
                    ColumnLayout {
                        id: readCol
                        width: readFlick.width
                        spacing: Theme.s3
                        Text {
                            Layout.fillWidth: true
                            text: win.body ? (win.body.subject || qsTr("(no subject)")) : ""
                            wrapMode: Text.WordWrap
                            color: Theme.text
                            font.family: Theme.fUiTitle
                            font.pixelSize: 22
                            renderType: Theme.textCrisp
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Theme.s3
                            Avatar { size: 42; name: win.body && win.body.from ? win.body.from.name : ""; email: win.body && win.body.from ? win.body.from.email : "" }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                RowLayout {
                                    Layout.fillWidth: true
                                    Text { text: win.body ? win.who(win.body.from) : ""; color: Theme.text; font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: Font.DemiBold; renderType: Theme.textCrisp }
                                    Label { Layout.fillWidth: true; text: win.body && win.body.from ? "<" + win.body.from.email + ">" : "" }
                                    Label { text: win.body ? Qt.formatDateTime(new Date(win.body.date * 1000), "ddd d MMM yyyy, hh:mm") : "" }
                                }
                                Label { Layout.fillWidth: true; text: win.body ? qsTr("To: %1").arg(win.whoList(win.body.to)) + (win.body.cc.length ? "   " + qsTr("Cc: %1").arg(win.whoList(win.body.cc)) : "") : "" }
                            }
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Theme.s2
                            Tool { icon: "prev"; mark: qsTr("Reply"); onTapped: win.reply(false) }
                            Tool { icon: "layers"; mark: qsTr("Reply all"); visible: !!win.body && (win.body.to.length + win.body.cc.length) > 1; onTapped: win.reply(true) }
                            Tool { icon: "next"; mark: qsTr("Forward"); onTapped: win.forward() }
                            Item { Layout.fillWidth: true }
                            AppSeg {
                                visible: !!win.body && win.body.hasHtml
                                small: true
                                options: [{ value: false, label: qsTr("Reader") }, { value: true, label: qsTr("Original") }]
                                value: win.original
                                onSelected: function (v) { win.original = v; }
                            }
                        }
                        // pictures blocked
                        Rectangle {
                            visible: !!win.body && win.body.blocked > 0 && !win.showRemote
                            Layout.fillWidth: true
                            Layout.preferredHeight: 38
                            radius: Theme.r1
                            color: Theme.elevated
                            border.width: Theme.hair
                            border.color: Theme.lookSeam
                            RowLayout {
                                anchors.fill: parent
                                anchors.leftMargin: Theme.s3
                                anchors.rightMargin: Theme.s2
                                NyxIcon { name: "shield"; size: 16; color: Theme.accent }
                                Label { Layout.fillWidth: true; color: Theme.text; text: win.body ? (win.body.blocked === 1 ? qsTr("1 picture from the internet was blocked so the sender can't see you opened this.") : qsTr("%1 pictures from the internet were blocked so the sender can't see you opened this.").arg(win.body.blocked)) : "" }
                                Tool { mark: qsTr("Show pictures"); onTapped: { win.showRemote = true; if (win.curMsg) win.loadBody(win.curMsg); } }
                            }
                        }
                        // the message itself
                        Rectangle {
                            Layout.fillWidth: true
                            Layout.preferredHeight: bodyText.implicitHeight + (win.original ? Theme.s6 * 2 : 0)
                            radius: Theme.r2
                            color: win.original ? Paper.paper.bg : "transparent"
                            Text {
                                id: bodyText
                                x: win.original ? Theme.s6 : 0
                                y: win.original ? Theme.s6 : 0
                                width: parent.width - (win.original ? Theme.s6 * 2 : 0)
                                textFormat: Text.RichText
                                wrapMode: Text.Wrap
                                text: !win.body ? "" : win.original && win.body.original ? win.body.original : String(win.body.html).replace(/@@QUOTE@@/g, String(Theme.textMuted))
                                color: win.original ? Paper.paper.ink : Theme.text
                                linkColor: win.original ? Paper.paper.link : Theme.accent
                                font.family: Theme.fUi
                                font.pixelSize: Theme.tBody + 1
                                lineHeight: 1.15
                                renderType: Theme.textCrisp
                                onLinkHovered: function (l) { win.hoverLink = l; }
                                onLinkActivated: function (l) { win.openLink(l); }
                                HoverHandler { cursorShape: bodyText.hoveredLink.length ? Qt.PointingHandCursor : Qt.IBeamCursor }
                            }
                        }
                        // attachments
                        AppCap { visible: !!win.body && win.body.attachments.length > 0; label: win.body ? (win.body.attachments.length === 1 ? qsTr("1 attachment") : qsTr("%1 attachments").arg(win.body.attachments.length)) : "" }
                        Flow {
                            Layout.fillWidth: true
                            visible: !!win.body && win.body.attachments.length > 0
                            spacing: Theme.s2
                            Repeater {
                                model: win.body ? win.body.attachments : []
                                delegate: Rectangle {
                                    id: chip
                                    required property var modelData
                                    width: Math.min(280, chipRow.implicitWidth + Theme.s3 * 2)
                                    height: 44
                                    radius: Theme.r1
                                    color: Theme.elevated
                                    border.width: Theme.hair
                                    border.color: chipHov.hovered ? Theme.tokenAccentHairline : Theme.lookSeam
                                    RowLayout {
                                        id: chipRow
                                        anchors.fill: parent
                                        anchors.leftMargin: Theme.s3
                                        anchors.rightMargin: Theme.s2
                                        spacing: Theme.s2
                                        NyxIcon { name: /^image\//.test(chip.modelData.type) ? "img" : /pdf|text/.test(chip.modelData.type) ? "note" : "clip"; size: 18; color: Theme.accent }
                                        ColumnLayout {
                                            spacing: 0
                                            Text { Layout.maximumWidth: 150; text: chip.modelData.name; elide: Text.ElideMiddle; color: Theme.text; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; renderType: Theme.textCrisp }
                                            Label { text: win.fmtSize(chip.modelData.size) }
                                        }
                                        Tool { icon: "eye"; tip: qsTr("Open"); onTapped: win.openAttachment(chip.modelData, false) }
                                        Tool { icon: "dl"; tip: qsTr("Save…"); onTapped: win.openAttachment(chip.modelData, true) }
                                    }
                                    HoverHandler { id: chipHov }
                                    TapHandler { acceptedButtons: Qt.LeftButton; onDoubleTapped: win.openAttachment(chip.modelData, false) }
                                }
                            }
                            Tool { visible: !!win.body && win.body.attachments.length > 1; icon: "dl"; mark: qsTr("Save all"); onTapped: win.saveAllAttachments() }
                        }
                        // the rest of the conversation
                        AppCap { visible: win.threadOf(win.curMsg).length > 1; label: qsTr("In this conversation") }
                        Repeater {
                            model: win.threadOf(win.curMsg).length > 1 ? win.threadOf(win.curMsg) : []
                            delegate: AppRow {
                                id: tr
                                required property var modelData
                                Layout.fillWidth: true
                                icon: tr.modelData.uid === (win.curMsg ? win.curMsg.uid : -1) ? "eye" : "mail"
                                title: win.who(tr.modelData.from) + " — " + win.when(tr.modelData.date)
                                sub: tr.modelData.snippet || tr.modelData.subject
                                selected: tr.modelData.uid === (win.curMsg ? win.curMsg.uid : -1)
                                onTapped: { win.curKey = win.keyOf(tr.modelData); win.loadBody(tr.modelData); }
                            }
                        }
                        Label {
                            visible: !!win.body && win.body.unsubscribe.length > 0
                            text: qsTr("This came from a mailing list.") + " <a href=\"" + (win.body ? (/<(https?:[^>]+)>/.exec(win.body.unsubscribe) || ["", ""])[1] : "") + "\">" + qsTr("Unsubscribe") + "</a>"
                            textFormat: Text.StyledText
                            linkColor: Theme.accent
                            onLinkActivated: function (l) { if (l.length) win.openLink(l); }
                        }
                    }
                }
                ScrollRail { flick: readFlick; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom; visible: readFlick.visible }
            }

            // ── no account yet: the welcome ──
            Item {
                visible: win.accounts.length === 0
                Layout.fillWidth: true
                Layout.fillHeight: true
                ColumnLayout {
                    anchors.centerIn: parent
                    width: Math.min(520, parent.width - Theme.s8 * 2)
                    spacing: Theme.s4
                    NyxIcon { Layout.alignment: Qt.AlignHCenter; name: "mail"; size: 48; color: Theme.accent }
                    Text { Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter; text: qsTr("Your mail, in Nyxus"); color: Theme.text; font.family: Theme.fUiTitle; font.pixelSize: 24; renderType: Theme.textCrisp }
                    Text { Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap; text: qsTr("Add an account to read and send mail here. Thunderbird keeps working too."); color: Theme.textMuted; font.family: Theme.fUi; font.pixelSize: Theme.tBody; renderType: Theme.textCrisp }
                    SetButton { Layout.alignment: Qt.AlignHCenter; text: qsTr("Add an account"); onClicked: { setup.reset(); win.sheet = "setup"; } }
                }
            }
        }

        // ── the status line ──
        RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: 22
            Text {
                Layout.fillWidth: true
                text: win.hoverLink.length ? qsTr("Opens: %1").arg(win.hoverLink) : win.notice.length ? win.notice : win.curAcct ? qsTr("%1 messages · %2").arg(win.msgs.length).arg(win.curAcct.email) : ""
                color: win.hoverLink.length ? Theme.accent : win.notice.length ? Theme.text : Theme.textDim
                elide: Text.ElideMiddle
                font.family: win.hoverLink.length ? Theme.fNum : Theme.fUi
                font.pixelSize: Theme.tLabel
                renderType: Theme.textCrisp
            }
        }
    }

    // the chip that follows the pointer while messages are dragged onto a folder
    Rectangle {
        id: ghost
        property var rows: []
        visible: ghost.Drag.active
        z: 99
        width: Math.min(280, ghostText.implicitWidth + Theme.s4 * 2 + 20)
        height: 34
        radius: Theme.r1
        color: Theme.elevated
        border.width: Theme.hair
        border.color: Theme.tokenAccentHairline
        Drag.keys: ["nyxus-mail-msg"]
        Drag.hotSpot.x: 0
        Drag.hotSpot.y: ghost.height / 2
        RowLayout {
            anchors.centerIn: parent
            spacing: Theme.s2
            NyxIcon { name: "mail"; size: 14; color: Theme.accent }
            Text { id: ghostText; Layout.maximumWidth: 230; elide: Text.ElideRight; text: ghost.rows.length === 1 ? (ghost.rows[0].subject || qsTr("(no subject)")) : qsTr("%1 messages").arg(ghost.rows.length); color: Theme.text; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; renderType: Theme.textCrisp }
        }
    }

    // ══ UNDO SEND ═══════════════════════════════════════════════════════════════════════════════
    Rectangle {
        visible: win.undoLeft > 0
        z: 80
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Theme.s8
        width: undoRow.implicitWidth + Theme.s5 * 2
        height: 46
        radius: Theme.r2
        color: Theme.elevated
        border.width: Theme.hair
        border.color: Theme.tokenAccentHairline
        RowLayout {
            id: undoRow
            anchors.centerIn: parent
            spacing: Theme.s4
            NyxIcon { name: "next"; size: 16; color: Theme.accent }
            Text { text: qsTr("Sending in %1 s…").arg(win.undoLeft); color: Theme.text; font.family: Theme.fUi; font.pixelSize: Theme.tBody; renderType: Theme.textCrisp }
            SetButton { text: qsTr("Undo"); onClicked: win.undoSend() }
        }
    }

    // ══ COMPOSE ═════════════════════════════════════════════════════════════════════════════════
    Item {
        anchors.fill: parent
        visible: win.composeOn
        z: 70
        Rectangle { anchors.fill: parent; color: Theme.void_; opacity: 0.45 }
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onWheel: function (w) { w.accepted = true; } }   // nothing behind the message is clickable
        DropArea {
            anchors.fill: parent
            keys: ["text/uri-list"]
            onDropped: function (drop) {
                var ps = [];
                for (var i = 0; i < drop.urls.length; i++) { var u = String(drop.urls[i]); if (u.indexOf("file://") === 0) ps.push(decodeURIComponent(u.substring(7))); }
                if (ps.length) { win.addAttachments(ps); drop.accept(); }
            }
        }
        Rectangle {
            id: card
            anchors.centerIn: parent
            width: Math.min(parent.width - Theme.s8 * 2, 860)
            height: Math.min(parent.height - Theme.s6 * 2, 640)
            radius: Theme.r3
            color: Theme.elevated
            border.width: Theme.hair
            border.color: Theme.lookSeam
            Keys.onPressed: function (ev) { ev.accepted = win.onKey(ev.key, ev.modifiers, ev.text); }
            ColumnLayout {
                anchors.fill: parent
                anchors.margins: Theme.s5
                spacing: Theme.s2
                RowLayout {
                    Layout.fillWidth: true
                    Text { Layout.fillWidth: true; text: cSubj.text.length ? cSubj.text : qsTr("New message"); elide: Text.ElideRight; color: Theme.text; font.family: Theme.fUiTitle; font.pixelSize: 20; renderType: Theme.textCrisp }
                    Label { text: win.draft.id ? qsTr("Draft saved") : "" }
                    Tool { icon: "x"; tip: qsTr("Close (kept in Drafts)"); keys: "Esc"; onTapped: { win.saveDraftNow(); win.composeOn = false; } }
                }
                RowLayout {
                    Layout.fillWidth: true
                    visible: win.accounts.length > 1
                    Label { Layout.preferredWidth: 56; text: qsTr("From") }
                    AppSeg {
                        small: true
                        options: win.accounts.map(function (a) { return { value: a.id, label: a.email }; })
                        value: win.draft.account
                        onSelected: function (v) { var d = Object.assign({}, win.draft); d.account = v; win.draft = d; }
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Label { Layout.preferredWidth: 56; text: qsTr("To") }
                    SetField { id: cTo; Layout.fillWidth: true; placeholder: qsTr("name@example.com, …"); onEdited: function (t) { win.composeEdited(); suggest.from = cTo; suggest.word = t.split(/[,;]/).pop().trim(); } }
                    Tool { mark: win.showCc ? qsTr("Hide Cc") : qsTr("Cc / Bcc"); onTapped: win.showCc = !win.showCc }
                }
                RowLayout {
                    Layout.fillWidth: true
                    visible: win.showCc
                    Label { Layout.preferredWidth: 56; text: qsTr("Cc") }
                    SetField { id: cCc; Layout.fillWidth: true; onEdited: function (t) { win.composeEdited(); suggest.from = cCc; suggest.word = t.split(/[,;]/).pop().trim(); } }
                }
                RowLayout {
                    Layout.fillWidth: true
                    visible: win.showCc
                    Label { Layout.preferredWidth: 56; text: qsTr("Bcc") }
                    SetField { id: cBcc; Layout.fillWidth: true; placeholder: qsTr("hidden from the other people"); onEdited: function (t) { win.composeEdited(); suggest.from = cBcc; suggest.word = t.split(/[,;]/).pop().trim(); } }
                }
                // address suggestions
                Flow {
                    id: suggest
                    property var from: null
                    property string word: ""
                    readonly property var hits: {
                        var w = suggest.word.toLowerCase();
                        if (w.length < 2 || !suggest.from || !suggest.from.editing) return [];
                        return win.contacts.filter(function (c) { return (c.email + " " + c.name).toLowerCase().indexOf(w) >= 0; }).slice(0, 5);
                    }
                    Layout.fillWidth: true
                    Layout.leftMargin: 56 + Theme.s2
                    visible: suggest.hits.length > 0
                    spacing: Theme.s2
                    Repeater {
                        model: suggest.hits
                        delegate: SetButton {
                            required property var modelData
                            text: modelData.name ? modelData.name + " <" + modelData.email + ">" : modelData.email
                            onClicked: {
                                var f = suggest.from, parts = f.text.split(/[,;]/);
                                parts[parts.length - 1] = " " + text;
                                f.text = parts.join(",").replace(/^\s+/, "") + ", ";
                                suggest.word = "";
                                f.focusField();
                                win.composeEdited();
                            }
                        }
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Label { Layout.preferredWidth: 56; text: qsTr("Subject") }
                    SetField { id: cSubj; Layout.fillWidth: true; onEdited: function (t) { win.composeEdited(); if (win.sendError.length) win.sendError = ""; } }
                }
                Rectangle {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    radius: Theme.r2
                    color: Theme.surface
                    border.width: Theme.hair
                    border.color: cBody.activeFocus ? Theme.tokenAccentHairline : Theme.lookSeam
                    Flickable {
                        id: cFlick
                        anchors.fill: parent
                        anchors.margins: Theme.s3
                        contentHeight: cBody.implicitHeight
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        TextEdit {
                            id: cBody
                            width: cFlick.width
                            wrapMode: TextEdit.Wrap
                            textFormat: TextEdit.PlainText
                            color: Theme.text
                            selectionColor: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.35)
                            selectedTextColor: Theme.text
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tBody + 1
                            selectByMouse: true
                            onTextChanged: win.composeEdited()
                            onCursorRectangleChanged: {
                                var r = cBody.cursorRectangle;
                                if (r.y < cFlick.contentY) cFlick.contentY = r.y;
                                else if (r.y + r.height > cFlick.contentY + cFlick.height) cFlick.contentY = r.y + r.height - cFlick.height;
                            }
                            Keys.onPressed: function (ev) { ev.accepted = win.onKey(ev.key, ev.modifiers, ev.text); }
                        }
                    }
                    ScrollRail { flick: cFlick; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom }
                }
                Flow {
                    Layout.fillWidth: true
                    visible: (win.draft.attachments || []).length > 0
                    spacing: Theme.s2
                    Repeater {
                        model: win.draft.attachments || []
                        delegate: Rectangle {
                            id: ac
                            required property var modelData
                            width: acRow.implicitWidth + Theme.s3 * 2; height: 30; radius: Theme.r1
                            color: Theme.surface; border.width: Theme.hair; border.color: Theme.lookSeam
                            RowLayout {
                                id: acRow
                                anchors.centerIn: parent
                                spacing: Theme.s2
                                NyxIcon { name: "clip"; size: 14; color: Theme.accent }
                                Text { text: String(ac.modelData).split("/").pop(); color: Theme.text; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; renderType: Theme.textCrisp }
                                NyxIcon {
                                    name: "x"; size: 12; color: Theme.textMuted
                                    TapHandler { onTapped: { var d = Object.assign({}, win.draft); d.attachments = d.attachments.filter(function (p) { return p !== ac.modelData; }); win.draft = d; win.composeEdited(); } }
                                }
                            }
                        }
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: Theme.s2
                    SetButton { text: qsTr("Send"); onClicked: win.send() }
                    Tool { icon: "clip"; mark: qsTr("Attach"); tip: qsTr("Attach files (or drop them here)"); onTapped: win.pickAttachments() }
                    Label { Layout.fillWidth: true; text: win.sendError.length ? win.sendError : qsTr("Ctrl+Enter sends · Esc keeps it in Drafts"); color: win.sendError.length ? Theme.warn : Theme.textDim }
                    Tool { icon: "trash"; mark: qsTr("Discard"); onTapped: win.discardCompose() }
                }
            }
        }
    }

    // ══ SHEETS: account setup, account settings, preferences ════════════════════════════════════
    Item {
        anchors.fill: parent
        visible: win.sheet === "setup" || win.sheet === "account" || win.sheet === "prefs"
        z: 85
        Rectangle { anchors.fill: parent; color: Theme.void_; opacity: 0.55 }
        // a click OUTSIDE the card closes it; the card's own MouseArea keeps clicks inside from reaching this one
        MouseArea { anchors.fill: parent; onClicked: { if (!setup.busy && (win.accounts.length || win.sheet !== "setup")) win.sheet = ""; } }
        Rectangle {
            anchors.centerIn: parent
            width: Math.min(parent.width - Theme.s8 * 2, 640)
            height: Math.min(parent.height - Theme.s8 * 2, sheetFlick.contentHeight + Theme.s6 * 2)
            radius: Theme.r3
            color: Theme.elevated
            border.width: Theme.hair
            border.color: Theme.lookSeam
            MouseArea { anchors.fill: parent }
            Flickable {
                id: sheetFlick
                anchors.fill: parent
                anchors.margins: Theme.s6
                contentHeight: win.sheet === "setup" ? setup.implicitHeight : win.sheet === "account" ? acctSheet.implicitHeight : prefsCol.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                // ── setup ──
                ColumnLayout {
                    id: setup
                    visible: win.sheet === "setup"
                    width: sheetFlick.width
                    spacing: Theme.s3
                    property string provider: ""
                    property bool advanced: false
                    property bool busy: false
                    property string err: ""
                    property string errStep: ""
                    readonly property var preset: { for (var i = 0; i < win.presets.length; i++) if (win.presets[i].id === setup.provider) return win.presets[i]; return null; }
                    function reset() { setup.provider = ""; setup.advanced = false; setup.err = ""; setup.errStep = ""; setup.busy = false; }
                    function choose(id) {
                        setup.provider = id;
                        var p = setup.preset;
                        if (!p) return;
                        sImapHost.text = p.imap[0]; sImapPort.text = String(p.imap[1]); setup.imapSec = p.imap[2];
                        sSmtpHost.text = p.smtp[0]; sSmtpPort.text = String(p.smtp[1]); setup.smtpSec = p.smtp[2];
                        setup.advanced = id === "other";
                        Qt.callLater(function () { sName.focusField(); });
                    }
                    property string imapSec: "ssl"
                    property string smtpSec: "ssl"
                    function guessFromEmail(e) {
                        var d = String(e).split("@")[1] || "";
                        if (!d.length || setup.provider !== "other") return;
                        for (var i = 0; i < win.presets.length; i++) if (win.presets[i].domains.indexOf(d.toLowerCase()) >= 0) { var keep = e; setup.choose(win.presets[i].id); sEmail.text = keep; return; }
                        if (!sImapHost.text.length) sImapHost.text = "imap." + d;
                        if (!sSmtpHost.text.length) sSmtpHost.text = "smtp." + d;
                    }
                    function blob() {
                        return JSON.stringify({ name: sName.text, email: sEmail.text, user: sUser.text, provider: setup.provider,
                                                imapHost: sImapHost.text, imapPort: Number(sImapPort.text), imapSec: setup.imapSec,
                                                smtpHost: sSmtpHost.text, smtpPort: Number(sSmtpPort.text), smtpSec: setup.smtpSec });
                    }
                    function signIn() {
                        setup.busy = true; setup.err = "";
                        net.run(["addaccount", setup.blob()], function (r) {
                            setup.busy = false;
                            if (!r.ok) { setup.err = r.error; setup.errStep = r.step || ""; if (r.step === "imap" || r.step === "smtp") setup.advanced = setup.advanced || setup.provider === "other"; return; }
                            win.sheet = "";
                            sPass.text = "";
                            win.say(r.secretIn === "keyring" ? qsTr("%1 is set up. The password is in the system keyring.").arg(r.account.email) : qsTr("%1 is set up. The password is kept in a private file only you can read.").arg(r.account.email));
                            win.acctId = r.account.id;
                            win.folder = "INBOX";
                            win.loadAccounts(false);
                        }, sPass.text);
                    }
                    function state() { return JSON.stringify({ provider: setup.provider, busy: setup.busy, err: setup.err, step: setup.errStep, advanced: setup.advanced, imap: sImapHost.text + ":" + sImapPort.text + ":" + setup.imapSec }); }

                    Text { text: setup.provider.length ? qsTr("Sign in to %1").arg(setup.preset ? setup.preset.name : "") : qsTr("Add a mail account"); color: Theme.text; font.family: Theme.fUiTitle; font.pixelSize: 22; renderType: Theme.textCrisp }
                    Text { Layout.fillWidth: true; visible: !setup.provider.length; wrapMode: Text.WordWrap; text: qsTr("Pick your mail provider. Nyxus Mail talks to it directly (IMAP and SMTP); nothing goes through anyone else."); color: Theme.textMuted; font.family: Theme.fUi; font.pixelSize: Theme.tBody; renderType: Theme.textCrisp }
                    GridLayout {
                        visible: !setup.provider.length
                        Layout.fillWidth: true
                        columns: 2
                        columnSpacing: Theme.s2
                        rowSpacing: Theme.s2
                        Repeater {
                            model: win.presets
                            delegate: AppRow {
                                id: pr
                                required property var modelData
                                Layout.fillWidth: true
                                icon: "mail"
                                title: pr.modelData.name
                                sub: pr.modelData.domains.length ? pr.modelData.domains.slice(0, 2).join(", ") : qsTr("Any IMAP provider")
                                onTapped: setup.choose(pr.modelData.id)
                            }
                        }
                    }
                    // the sign-in form
                    ColumnLayout {
                        visible: setup.provider.length > 0
                        Layout.fillWidth: true
                        spacing: Theme.s2
                        Rectangle {
                            visible: !!setup.preset && setup.preset.help.length > 0
                            Layout.fillWidth: true
                            Layout.preferredHeight: helpCol.implicitHeight + Theme.s3 * 2
                            radius: Theme.r1
                            color: Theme.surface
                            border.width: Theme.hair
                            border.color: Theme.lookSeam
                            ColumnLayout {
                                id: helpCol
                                anchors.fill: parent
                                anchors.margins: Theme.s3
                                spacing: Theme.s1
                                RowLayout {
                                    NyxIcon { name: "key"; size: 16; color: Theme.accent }
                                    Text { Layout.fillWidth: true; wrapMode: Text.WordWrap; text: setup.preset ? setup.preset.help : ""; color: Theme.text; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; renderType: Theme.textCrisp }
                                }
                                Label {
                                    visible: !!setup.preset && setup.preset.url.length > 0
                                    text: "<a href=\"" + (setup.preset ? setup.preset.url : "") + "\">" + qsTr("Open that page in the browser") + "</a>"
                                    textFormat: Text.StyledText
                                    linkColor: Theme.accent
                                    onLinkActivated: function (l) { Quickshell.execDetached(["xdg-open", l]); }
                                }
                            }
                        }
                        Label { text: qsTr("Your name (people see this)") }
                        SetField { id: sName; Layout.fillWidth: true; placeholder: qsTr("Sam Sample") }
                        Label { text: qsTr("Email address") }
                        SetField { id: sEmail; Layout.fillWidth: true; invalid: setup.errStep === "email"; placeholder: "name@example.com"; onEdited: function (t) { if (!sUserEdited.value) sUser.text = t; }; onAccepted: setup.guessFromEmail(sEmail.text) }
                        QtObject { id: sUserEdited; property bool value: false }
                        Label { text: setup.provider === "other" || setup.provider === "proton" ? qsTr("Password") : qsTr("App password") }
                        SetField {
                            id: sPass
                            Layout.fillWidth: true
                            invalid: setup.errStep === "password"
                            placeholder: qsTr("Paste the password here")
                            Component.onCompleted: sPass.inputItem.echoMode = TextInput.Password
                            onAccepted: if (!setup.busy) setup.signIn()
                        }
                        Label { Layout.fillWidth: true; wrapMode: Text.WordWrap; color: Theme.textDim; text: win.keyring ? qsTr("The password is kept in the system keyring.") : qsTr("No system keyring was found: the password is kept in a private file only your user can read (~/.config/nyxus/mail).") }
                        Tool { mark: setup.advanced ? qsTr("Hide server settings") : qsTr("Server settings…"); onTapped: setup.advanced = !setup.advanced }
                        GridLayout {
                            visible: setup.advanced
                            Layout.fillWidth: true
                            columns: 4
                            columnSpacing: Theme.s2
                            rowSpacing: Theme.s2
                            Label { text: qsTr("Incoming (IMAP)") }
                            SetField { id: sImapHost; Layout.fillWidth: true; invalid: setup.errStep === "imap" || setup.errStep === "servers"; placeholder: "imap.example.com" }
                            SetField { id: sImapPort; numeric: true; Layout.preferredWidth: 70 }
                            AppSeg { small: true; options: [{ value: "ssl", label: "SSL" }, { value: "starttls", label: "STARTTLS" }, { value: "none", label: qsTr("None") }]; value: setup.imapSec; onSelected: function (v) { setup.imapSec = v; } }
                            Label { text: qsTr("Outgoing (SMTP)") }
                            SetField { id: sSmtpHost; Layout.fillWidth: true; invalid: setup.errStep === "smtp" || setup.errStep === "servers"; placeholder: "smtp.example.com" }
                            SetField { id: sSmtpPort; numeric: true; Layout.preferredWidth: 70 }
                            AppSeg { small: true; options: [{ value: "ssl", label: "SSL" }, { value: "starttls", label: "STARTTLS" }, { value: "none", label: qsTr("None") }]; value: setup.smtpSec; onSelected: function (v) { setup.smtpSec = v; } }
                            Label { text: qsTr("User name") }
                            SetField { id: sUser; Layout.columnSpan: 3; Layout.fillWidth: true; onEdited: sUserEdited.value = true }
                        }
                        Rectangle {
                            visible: setup.err.length > 0
                            Layout.fillWidth: true
                            Layout.preferredHeight: errT.implicitHeight + Theme.s3 * 2
                            radius: Theme.r1
                            color: Theme.surface
                            border.width: Theme.hair
                            border.color: Theme.warn
                            Text { id: errT; anchors.fill: parent; anchors.margins: Theme.s3; wrapMode: Text.WordWrap; text: setup.err; color: Theme.text; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; renderType: Theme.textCrisp }
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: Theme.s2
                            Tool { icon: "prev"; mark: qsTr("Other providers"); onTapped: setup.reset() }
                            Item { Layout.fillWidth: true }
                            Label { visible: setup.busy; text: qsTr("Signing in…"); color: Theme.accent }
                            SetButton { text: setup.busy ? qsTr("Checking…") : qsTr("Sign in"); enabled: !setup.busy; onClicked: setup.signIn() }
                        }
                    }
                    RowLayout {
                        visible: !setup.provider.length
                        Layout.fillWidth: true
                        Item { Layout.fillWidth: true }
                        Tool { visible: win.accounts.length > 0; mark: qsTr("Cancel"); onTapped: win.sheet = "" }
                    }
                }

                // ── account settings ──
                ColumnLayout {
                    id: acctSheet
                    visible: win.sheet === "account"
                    width: sheetFlick.width
                    spacing: Theme.s3
                    function load() { if (!win.curAcct) return; aName.text = win.curAcct.name || ""; aSig.text = win.curAcct.signature || ""; }
                    Text { text: win.curAcct ? win.curAcct.email : ""; color: Theme.text; font.family: Theme.fUiTitle; font.pixelSize: 22; renderType: Theme.textCrisp }
                    Label { text: win.curAcct ? qsTr("Incoming %1 · outgoing %2 · password in the %3").arg(win.curAcct.imapHost).arg(win.curAcct.smtpHost).arg(win.curAcct.secretIn === "keyring" ? qsTr("system keyring") : qsTr("private file")) : "" }
                    Label { text: qsTr("Your name") }
                    SetField { id: aName; Layout.fillWidth: true }
                    Label { text: qsTr("Signature (added under new messages and replies)") }
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: 110
                        radius: Theme.r1
                        color: Theme.surface
                        border.width: Theme.hair
                        border.color: aSig.activeFocus ? Theme.tokenAccentHairline : Theme.lookSeam
                        TextEdit { id: aSig; anchors.fill: parent; anchors.margins: Theme.s3; wrapMode: TextEdit.Wrap; color: Theme.text; font.family: Theme.fUi; font.pixelSize: Theme.tBody; selectByMouse: true; selectionColor: Qt.rgba(Theme.accent.r, Theme.accent.g, Theme.accent.b, 0.35) }
                    }
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.s2
                        Tool {
                            icon: "trash"; mark: qsTr("Remove this account")
                            onTapped: ask.show({ title: qsTr("Remove %1 from Mail?").arg(win.curAcct.email), body: qsTr("Its mail stays on the server and in other apps. Only this computer's copy and the saved password go."),
                                                 choices: [{ id: "rm", label: qsTr("Remove account") }], defaultId: "rm" }, function (id) {
                                if (id !== "rm") return;
                                net.run(["removeaccount", win.acctId], function (r) { if (r.ok) { win.sheet = ""; win.say(qsTr("Account removed")); win.loadAccounts(true); } else win.say(r.error); });
                            })
                        }
                        Item { Layout.fillWidth: true }
                        Tool { mark: qsTr("Cancel"); onTapped: win.sheet = "" }
                        SetButton {
                            text: qsTr("Save")
                            onClicked: net.run(["editaccount", win.acctId, JSON.stringify({ name: aName.text, signature: aSig.text })], function (r) {
                                if (!r.ok) { win.say(r.error); return; }
                                win.sheet = ""; win.say(qsTr("Account saved")); win.loadAccounts(false);
                            })
                        }
                    }
                }

                // ── preferences ──
                ColumnLayout {
                    id: prefsCol
                    visible: win.sheet === "prefs"
                    width: sheetFlick.width
                    spacing: Theme.s3
                    Text { text: qsTr("Mail preferences"); color: Theme.text; font.family: Theme.fUiTitle; font.pixelSize: 22; renderType: Theme.textCrisp }
                    Label { text: qsTr("Check for new mail") }
                    AppSeg { small: true; options: [{ value: 0, label: qsTr("Manually") }, { value: 1, label: qsTr("Every minute") }, { value: 5, label: qsTr("5 min") }, { value: 15, label: qsTr("15 min") }, { value: 30, label: qsTr("30 min") }]; value: win.prefs.checkEvery; onSelected: function (v) { win.setPref("checkEvery", v); } }
                    Label { text: qsTr("Mark a message as read") }
                    AppSeg { small: true; options: [{ value: 0, label: qsTr("Right away") }, { value: 1, label: qsTr("After a second") }, { value: 3, label: qsTr("After 3 seconds") }, { value: -1, label: qsTr("Only when I say") }]; value: win.prefs.markRead; onSelected: function (v) { win.setPref("markRead", v); } }
                    Label { text: qsTr("Pictures from the internet") }
                    AppSeg { small: true; options: [{ value: "block", label: qsTr("Block (private)") }, { value: "show", label: qsTr("Always show") }]; value: win.prefs.remote; onSelected: function (v) { win.setPref("remote", v); } }
                    Label { text: qsTr("New mail") }
                    AppSeg { small: true; options: [{ value: true, label: qsTr("Notify me") }, { value: false, label: qsTr("Stay quiet") }]; value: win.prefs.notify; onSelected: function (v) { win.setPref("notify", v); } }
                    Label { text: qsTr("Conversations") }
                    AppSeg { small: true; options: [{ value: true, label: qsTr("Group replies") }, { value: false, label: qsTr("Every message on its own") }]; value: win.prefs.threads; onSelected: function (v) { win.setPref("threads", v); } }
                    RowLayout { Layout.fillWidth: true; Item { Layout.fillWidth: true } SetButton { text: qsTr("Done"); onClicked: win.sheet = "" } }
                }
            }
        }
    }
    PrintSheet { id: prn; anchors.fill: parent; z: 91; onPrinted: function (msg) { win.say(msg); } }
    AskSheet { id: ask; anchors.fill: parent; z: 95 }
}
