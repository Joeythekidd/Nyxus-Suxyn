pragma ComponentBehavior: Bound
// Nyxus Suxyn — MAIL (Q-039a, 2026-12-04; Q-039a2 the Thunderbird replacement, same day). A native mail client in
// the shell's glass, the way Apple Mail, Outlook and Thunderbird work: accounts on the left, the list, the message.
//
// DECISION (ledger row app-mail + owner decision #35): NATIVE, over standard IMAP + SMTP (mail-io.py, Python standard
// library only) — "use that instead of thunderbird … any of my emails on there, icloud included". Thunderbird stays
// installed and untouched; Mail never opens a Thunderbird compose window.
//
//   ACCOUNTS   iCloud, Gmail, Outlook.com / Hotmail (Microsoft sign-in), Yahoo, AOL, Fastmail, Proton (Bridge) and any
//              IMAP server; found from the address (MailSetup.qml); several accounts with a colour each, label, order,
//              signatures, other From addresses; All inboxes; the password in the keyring (else a 0600 file)
//   FOLDERS    every server folder, special ones first (iCloud "Sent Messages" … mapped by SPECIAL-USE / XLIST / name),
//              Gmail labels as a group; new / rename / delete / empty; smart folders: VIP, Flagged, Snoozed, Scheduled,
//              Follow-ups, unsent drafts and saved searches
//   LIST       conversations on or off, density, 0–3 preview lines, reading pane right / below / off; unread, star,
//              colour flag, VIP, muted, attachment, replied, labels; search words (from: has:attachment is:unread
//              after: …) as chips; Enter asks the server; multi-select; drag to a folder; 5,000 messages scroll smoothly
//   READING    safe rich text (no scripts, forms or trackers; internet pictures blocked until asked); Reader / Original;
//              a link whose words name another site is stopped and shown; risky attachments warn; drag attachments
//              out; the rest of the conversation; quick replies; unsubscribe (one-click, email or the page)
//   ACTIONS    reply, reply all, forward, archive, delete, junk, move, read, star, flag colour, snooze, remind me,
//              mute, block, VIP, rule from a message, save / open .eml, print — toolbar, menus and keys (? lists them)
//   WRITING    MailCompose.qml: rich text or plain, spelling, From identities, templates, completion, send later,
//              undo send, follow-up reminder, attachment warnings, drafts every 2 s
//   ALWAYS     push (IMAP IDLE) with reconnect, a check timer, notifications with Reply / Archive / Mark read, the
//              unread count on the taskbar, scheduled mail goes out — also while the window is closed
import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import "MailPalette.js" as Paper
import "MailLogic.js" as ML
import "./appkit"
import "./mail"

AppWindow {
    id: win

    titleText: qsTr("Mail")
    iconName: "nyxus-mail"
    escCloses: false
    subtitleText: win.composeOn ? qsTr("New message") : win.curAcct ? (win.folderLabel + " — " + win.acctName(win.curAcct)) : win.accounts.length ? win.folderLabel : win.fileOpen ? qsTr("Opened file") : qsTr("Set up mail")
    open: Bus.mailOpen
    onDismissed: {
        if (win.composeOn && !win.composer.isEmpty()) win.composer.keep(function (r) {
            if (!r.ok) Bus.announceWith(qsTr("Your message is not saved"), qsTr("It stays open in Mail until it can be. %1").arg(r.error), "Mail", "notification", [], true, false);
        });
        Bus.mailOpen = false;
    }
    implicitWidth: 1280
    implicitHeight: 800
    minimumSize: Qt.size(900, 540)

    // ══ STATE ══════════════════════════════════════════════════════════════════════════════════
    readonly property string io: decodeURIComponent(String(Qt.resolvedUrl("mail-io.py")).replace(/^file:\/\//, ""))
    property bool started: false             // the window has been opened once (folders, lists)
    property bool booted: false              // prefs + accounts are known (the shell reads them ~20 s after start)
    property bool prefsLoaded: false         // prefs.json loaded cleanly (never notify from built-in defaults before load or on read fault)
    property string prefsError: ""           // non-empty when prefs.json could not be read
    property var prefs: ({ checkEvery: 5, notify: true, markRead: 1, remote: "block", threads: true, notifyVip: false, density: "comfortable",
                           previewLines: 2, pane: "right", undoSeconds: 10, push: true, keep: 2000, offline: 50, compose: "rich", spell: true,
                           spellLang: "en_US", quickReplies: [], blockAction: "junk", muteArchive: false, followDays: 3, background: true,
                           badge: true, attachWarn: true, threadOrder: "newest" })
    property bool keyring: false
    property bool hunspell: false
    property var dicts: []
    property var presets: []
    property var accounts: []
    property var folders: ({})               // account id -> folder rows
    property string acctId: ""
    property string folder: "INBOX"          // a folder, or @all @drafts @vip @flagged @snoozed @scheduled @followups @s:<n>
    readonly property var curAcct: win.acctById(win.acctId)
    readonly property bool virtualFolder: win.folder.charAt(0) === "@"
    readonly property var curFolderRow: { var fl = win.folders[win.acctId] || []; for (var i = 0; i < fl.length; i++) if (fl[i].name === win.folder) return fl[i]; return null; }
    readonly property string folderLabel: win.virtualLabel(win.folder) || (win.curFolderRow ? win.curFolderRow.label : win.folder)
    readonly property string folderUse: win.folder === "@drafts" ? "localdrafts" : win.folder === "@all" ? "inbox" : win.curFolderRow ? win.curFolderRow.use : ""
    property var msgs: []
    property var drafts: []
    property var outbox: []
    property var contacts: []
    property var marks: ({ flags: {}, muted: {}, snooze: [], remind: [] })
    property var rules: []
    property var vip: []
    property var blocked: []
    property var templates: []
    property var searches: []
    property var conn: ({})                  // account id -> {state: online|offline|connecting, error, retry, push}
    property var inboxUnread: ({})           // account id -> unread in the Inbox (the badge)
    property var stores: []                  // what is wrong with Mail's own files right now (mail-io.py _store)
    property var storeNotes: []              // what happened to them, until it is read
    readonly property bool acctsClosed: win.stores.some(function (s) { return s.what === "accounts" && (s.state === "closed" || s.state === "silent"); })
    // the list can not be used: that is not "no accounts", and the page says what it is
    readonly property bool acctsLost: !win.accounts.length && win.stores.some(function (s) { return s.what === "accounts" && s.state !== "backup"; })
    property string filter: "all"            // all | unread | starred | files
    property string query: ""
    property bool serverResults: false
    property bool syncing: false
    property string listError: ""
    property bool listLost: false            // the copy of the open folder on this computer can not be read: that is not "no mail"
    property real syncedAt: 0
    property var sel: ({})
    property string curKey: ""
    property int anchorIdx: -1
    property var body: null
    property bool bodyLoading: false
    property string bodyError: ""
    property bool showRemote: false
    property bool original: false
    property bool readOpen: false            // reading pane "off": the message fills the window
    property string hoverLink: ""
    property string notice: ""
    property string sheet: ""                // "" | setup | account | prefs | rules | templates | vip | blocked | keys | prompt | when | unsub
    property bool composeOn: false
    property int undoLeft: 0
    property var pendingSend: null
    property var pendingKept: null           // (then): then() once the disk has answered about that letter
    property var pendingOpen: null           // {acct, folder, uid, then} from a notification button
    property var openRow: null               // the letter openMsg was given: it stays the open one when the list has no row for it (T-0269)
    property var afterOpen: null             // {key, act}: asked for while that letter was still being opened
    property var givenBack: []               // letters that did not go, waiting for the writer to be free: {d, why}
    property string defaultMailer: ""
    property var attPaths: ({})              // "acct:folder:uid:n" -> a private temp copy (drag out)
    property string lastSaved: ""
    property string benchResult: ""
    // ── the centerpiece (t0102): what the list and the reading stage need to know ──
    property bool keyNav: false              // the choice was last moved by a key: the chosen row wears the focus ring until the hand comes back
    // mail that came in during the last hour is "just in": its unread dot beats three times, once, and then rests
    readonly property real freshFloor: (win.syncedAt > 0 ? win.syncedAt : Date.now()) / 1000 - 3600
    property var beaten: ({})                // the messages whose dot has had its beat (kept by key, never announced: nothing redraws)
    function fileKind(n) { var m = /\.([A-Za-z0-9]{1,5})$/.exec(String(n || "")); return m ? m[1].toUpperCase() : ""; }

    readonly property var vipSet: { var s = {}; win.vip.forEach(function (e) { s[String(e).toLowerCase()] = true; }); return s; }
    readonly property var snoozedMids: { var s = {}; (win.marks.snooze || []).forEach(function (x) { s[x.mid] = x.until; }); return s; }
    readonly property int unreadTotal: { var n = 0; for (var k in win.inboxUnread) n += win.inboxUnread[k] || 0; return n; }
    onUnreadTotalChanged: Bus.mailUnread = win.prefs.badge ? win.unreadTotal : 0
    readonly property bool alive: Bus.mailOpen || (win.booted && win.prefs.background)
    // AppSlot: with an account and "When Mail is closed" on, push, reminders and scheduled mail work from here all day; a letter
    // being written, an undo that is still counting, or a check in progress is never cut off either.
    readonly property bool keepAlive: (win.alive && win.accounts.length > 0) || win.composeOn || win.givenBack.length > 0 || win.undoLeft > 0 || win.pendingSend !== null || netLane.active || localLane.active      // a helper that sends or saves is not stopped halfway
                                      || netLane.active || reading.active || localLane.active || dialog.active || authLane.active

    function say(m) { win.notice = String(m || ""); noticeT.restart(); }
    Timer { id: noticeT; interval: 5000; onTriggered: win.notice = "" }
    function keyOf(m) { return (m.acct || win.acctId) + ":" + (m.folder || win.folder) + ":" + m.uid; }
    function acctById(id) { for (var i = 0; i < win.accounts.length; i++) if (win.accounts[i].id === id) return win.accounts[i]; return null; }
    function acctName(a) { return a ? (a.label && a.label.length ? a.label : a.email) : ""; }
    readonly property var acctTones: [(Theme.rose ? Theme.swaPlatinum : Theme.swaIceCyan), Theme.swaWeave, Theme.swaVioletFill, (Theme.rose ? Theme.swaRoseMagenta : Theme.swaAzure), Theme.swaGold, Theme.swaPlumFill, Theme.swaOkMi, Theme.swaWeaveGlow]
    function toneAt(i) { return win.acctTones[((i || 0) % 8 + 8) % 8]; }
    function acctTone(id) { var a = win.acctById(id); return a ? win.toneAt(a.colour) : Theme.swaTextLabel; }
    readonly property var flagTones: [Theme.swaDangerMi, Theme.swaWeave, Theme.swaGold, Theme.swaOkMi, Theme.swaAzure, Theme.swaVioletFill, Theme.swaPlumFill]
    function flagName(c) { return [qsTr("Red"), qsTr("Orange"), qsTr("Yellow"), qsTr("Green"), qsTr("Blue"), qsTr("Purple"), qsTr("Pink")][c] || ""; }
    function initials(n, e) {
        var s = String(n || e || "?").replace(/["']/g, "").trim();
        var p = s.split(/[\s.@_-]+/).filter(function (x) { return x.length; });
        return ((p[0] || "?").charAt(0) + (p.length > 1 ? p[1].charAt(0) : "")).toUpperCase();
    }
    readonly property var avatarTones: [(Theme.rose ? Theme.swaPlatinum : Theme.swaIceCyan), Theme.swaWeave, Theme.swaVioletFill, (Theme.rose ? Theme.swaRoseMagenta : Theme.swaAzure), Theme.swaGold, Theme.swaPlumFill]
    function tone(s) { var h = 0, t = String(s || ""); for (var i = 0; i < t.length; i++) h = (h * 31 + t.charCodeAt(i)) & 0xffff; return win.avatarTones[h % win.avatarTones.length]; }
    function who(a) { return a ? (a.name && a.name.length ? a.name : a.email) : ""; }
    function whoList(l) { return (l || []).map(function (a) { return win.who(a); }).join(", "); }
    function addrList(l) { return (l || []).map(function (a) { return a.name ? a.name.replace(/[<>,;"]/g, "") + " <" + a.email + ">" : a.email; }).join(", "); }
    function nameFor(e) { e = String(e).toLowerCase(); for (var i = 0; i < win.contacts.length; i++) if (String(win.contacts[i].email).toLowerCase() === e) return win.contacts[i].name || ""; return ""; }
    function hostOf(u) { var m = /^[a-z]+:\/\/([^\/:?#]+)/i.exec(String(u || "")); return m ? m[1] : String(u || ""); }
    function when(ts) {
        if (!ts) return "";
        var d = new Date(ts * 1000), now = new Date();
        var day0 = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime();
        if (d.getTime() >= day0 && d.getTime() < day0 + 86400000) return Qt.formatTime(d, Prefs.timeFmt);
        if (d.getTime() >= day0 - 86400000 && d.getTime() < day0) return qsTr("Yesterday");
        if (d.getTime() >= day0 - 6 * 86400000 && d.getTime() < day0) return Qt.formatDate(d, "ddd");
        if (d.getFullYear() === now.getFullYear()) return Qt.formatDate(d, "d MMM");
        return Qt.formatDate(d, "d MMM yyyy");
    }
    function whenWords(ms) {
        var d = new Date(ms), now = new Date(), day0 = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime();
        var t = Qt.formatTime(d, Prefs.timeFmt);
        if (ms >= day0 && ms < day0 + 86400000) return qsTr("today %1").arg(t);
        if (ms >= day0 + 86400000 && ms < day0 + 2 * 86400000) return qsTr("tomorrow %1").arg(t);
        if (ms < day0 + 7 * 86400000) return Qt.formatDateTime(d, ("dddd " + Prefs.timeFmt));
        return Qt.formatDateTime(d, ("ddd d MMM, " + Prefs.timeFmt));
    }
    function laterLabel(id) { return ({ later: qsTr("Later today"), evening: qsTr("This evening"), tomorrow: qsTr("Tomorrow morning"), weekend: qsTr("This weekend"), nextweek: qsTr("Next week") })[id] || id; }
    function groupOf(ts) {
        var now = new Date(), day0 = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime() / 1000;
        if (ts >= day0 + 86400) return qsTr("Coming up");
        if (ts >= day0) return qsTr("Today");
        if (ts >= day0 - 86400) return qsTr("Yesterday");
        if (ts >= day0 - 6 * 86400) return qsTr("This week");
        if (ts >= day0 - 30 * 86400) return qsTr("This month");
        return qsTr("Earlier");
    }
    function fmtSize(n) { return ML.size(n); }
    function virtualLabel(f) {
        if (f.indexOf("@s:") === 0) { var s = win.searches[parseInt(f.substring(3), 10)]; return s ? s.name : qsTr("Search"); }
        return ({ "@drafts": qsTr("Unsent drafts"), "@all": qsTr("All inboxes"), "@vip": qsTr("VIP"), "@flagged": qsTr("Flagged"), "@snoozed": qsTr("Snoozed"),
                  "@scheduled": qsTr("Scheduled"), "@followups": qsTr("Follow-ups"), "@file": qsTr("Opened file") })[f] || "";
    }
    function copyText(s) { Quickshell.execDetached(["wl-copy", "-n", "--", String(s)]); }
    function openWeb(u) { if (/^https?:\/\//i.test(String(u))) Quickshell.execDetached(["xdg-open", String(u)]); }
    function presetOf(aid) { var a = win.acctById(aid); if (!a) return null; for (var i = 0; i < win.presets.length; i++) if (win.presets[i].id === a.provider) return win.presets[i]; return null; }
    function maxMB(aid) { var p = win.presetOf(aid); return p && p.maxMB ? p.maxMB : 25; }
    function providerName(aid) { var p = win.presetOf(aid); return p && p.id !== "other" ? p.name : qsTr("your provider"); }

    // ══ MAIL'S OWN FILES (T-0155, T-0236) ═══════════════════════════════════════════════════════
    // The list of accounts, the saved passwords, and the lists and preferences. The helper says which file and what is wrong; the words are here.
    function storeWords(s) {
        var acc = s.what === "accounts", f = s.file;
        if (win.isList(s) && s.state !== "unsaved" && s.state !== "odd") return win.listWords(s);
        if (s.state === "silent") return qsTr("Mail can't read your list of accounts: %1. Your accounts are not gone.").arg(f);
        if (s.state === "closed") return (acc ? qsTr("Mail can't read your list of accounts: %1. Your accounts are not gone.") : qsTr("Mail can't read your saved passwords: %1. They are not gone.")).arg(f) + " "
            + qsTr("The file stays as it is, and nothing is saved to it until it can be read. Check that its drive is connected and that you are allowed to read it, then press Try again.");
        if (s.state === "damaged") return acc ? qsTr("Your list of accounts is damaged and has no backup: %1. Your mail is safe with your provider. Add your accounts again; the damaged file is kept beside the new one.").arg(f)
            : qsTr("Your saved passwords are damaged and have no backup: %1. Open each account's settings and type its password again; the damaged file is kept beside the new one.").arg(f);
        if (s.state === "backup") return (acc ? qsTr("Your list of accounts is damaged, so Mail uses its last good backup: %1. Check that every account is here.") : qsTr("Your saved passwords are damaged, so Mail uses their last good backup: %1. If an account can't sign in, type its password again in its settings.")).arg(f);
        if (s.state === "unsaved") return qsTr("%1 could not be saved, so nothing was changed. Check that the disk is not full, then try again.").arg(f);
        if (s.state === "partly") return qsTr("%1 could not be saved, so the change was not finished. Check that the disk is not full, then try again. If an account can't sign in, type its password again in its settings.").arg(f);
        if (s.state === "stray") return qsTr("%1 could not be saved, so the account was not added, but its password may still be in the file with your saved passwords. Check that the disk is not full, then try again.").arg(f);
        if (s.state === "copy") return qsTr("The account was not removed, because its password may be in a copy that Mail can't read right now: %1. Check that its drive is connected and that you are allowed to read it, then remove the account again. If that copy is gone for good, delete %1 first.").arg(f);
        if (s.state === "emptied") return qsTr("%1 was damaged and could hold the removed password, so nothing of it was kept. If another account can't sign in, type its password again in its settings.").arg(f);
        if (s.state === "left") return qsTr("A removed password may still be in %1, because Mail can't change that file. Delete it yourself.").arg(f);
        if (s.state === "odd") return qsTr("%1 had entries that Mail can't use. The rest works as before, and a copy of the whole file is kept as %2.").arg(f).arg(s.kept);
        return (s.state === "restored" ? (acc ? qsTr("%1 was damaged. Your last good backup is used now: check that every account is here.") : qsTr("%1 was damaged. Your last good backup is used now: if an account can't sign in, type its password again in its settings."))
                                       : (acc ? qsTr("%1 was damaged and had no backup, so a new list was started. Add your other accounts again.") : qsTr("%1 was damaged and had no backup. Type the passwords of your other accounts again in their settings."))).arg(f)
            + (s.kept ? " " + qsTr("The damaged file is kept as %1.").arg(s.kept) : "");
    }
    function isList(s) { return s.what !== "accounts" && s.what !== "secrets"; }
    function listWords(s) {
        var f = s.file, sorts = s.what === "rules" || s.what === "blocked" || s.what === "prefs";
        if (s.state === "restored") return qsTr("%1 was damaged. Your last good backup is used now.").arg(f) + (s.kept ? " " + qsTr("The damaged file is kept as %1.").arg(s.kept) : "");
        if (s.state === "aside") return qsTr("%1 was damaged and had no backup, so a new one was started.").arg(f) + (s.kept ? " " + qsTr("The damaged file is kept as %1.").arg(s.kept) : "");
        if (s.state === "backup") return qsTr("%1 is damaged, so Mail uses its last good backup.").arg(f);
        return (s.state === "damaged" ? qsTr("%1 is damaged and has no backup. The next change starts a new one; the damaged file is kept beside it.")
              : s.state === "shape" ? qsTr("Mail can't use what is in %1. The file stays as it is, and nothing is saved to it until it is put right or moved away.")
              : qsTr("Mail can't read %1. The file stays as it is, and nothing is saved to it until it can be read.")).arg(f)
            + (sorts ? " " + qsTr("Until then, new mail stays in the Inbox unsorted.") : "");
    }
    // why a list is not on the screen, or "": an empty one must not look like "you have none"
    function listBad(name) { var b = win.stores.filter(function (s) { return s.what === name && s.state !== "backup"; })[0]; return b ? win.storeWords(b) : ""; }
    function storeNow(s) { return s.state === "closed" || s.state === "silent" || s.state === "shape" || s.state === "damaged" || s.state === "backup"; }      // else it happened, and is said until it is read
    // Every answer of the helper comes through here first: its words in the person's language, and the two files' state.
    function heed(r) {
        if (r.store) r.error = win.storeWords(r.store);
        (r.errors || []).forEach(function (x) { if (x.store) x.error = win.storeWords(x.store); });
        [r.store].concat(r.notes || [], (r.errors || []).map(function (x) { return x.store; })).forEach(function (s) {
            if (!s) return;
            var now = win.storeNow(s), l = now ? win.stores : win.storeNotes;
            if (l.some(function (x) { return x.file === s.file && x.state === s.state; })) return;
            l = l.filter(function (x) { return !now || x.what !== s.what; }).concat([s]);
            if (now) win.stores = l; else win.storeNotes = l;
        });
    }
    function setStores(l) { l = win.stores.filter(win.isList).concat(l); if (JSON.stringify(l) !== JSON.stringify(win.stores)) win.stores = l; }      // the lists tell of themselves
    // what the answer about the accounts says is wrong; no usable answer is not "no accounts" (T-0269)
    function storesOf(r) {
        var l = Array.isArray(r.stores) ? r.stores : [];
        return r.ok && Array.isArray(r.accounts) || !r.ok && l.length ? l : [{ what: "accounts", state: "silent", file: "accounts.json", text: "" }];
    }
    function ownBad() { return win.stores.some(function (s) { return !win.isList(s); }); }
    function checkStores() {
        local.run(["accounts", "lists"], function (r) {
            var was = win.stores, now = win.storesOf(r);
            if (now.some(function (s) { return s.state === "silent"; })) { win.setStores(now); return; }
            var well = was.filter(function (s) { return !now.some(function (x) { return x.what === s.what; }); });      // can be used again
            if (JSON.stringify(now) !== JSON.stringify(was)) win.stores = now;
            if (well.some(win.isList)) win.loadOwn();
            if (!r.ok) return;
            if (r.accounts.length !== win.accounts.length || !r.accounts.length && !win.ownBad()) win.loadAccounts(true);
            else if (win.accounts.length && well.some(function (s) { return s.what !== "accounts"; })) win.checkAll();
        });
    }
    Timer { interval: 15000; repeat: true; running: Bus.mailOpen && win.booted && win.stores.length > 0; onTriggered: win.checkStores() }
    Binding { target: win; property: "subtitleText"; when: win.acctsLost && !win.composeOn; value: qsTr("Your accounts can't be read") }

    // ══ HELPER CALLS ════════════════════════════════════════════════════════════════════════════
    // Every server conversation runs in a separate process: the window never waits on the network.
    component Lane: Item {
        id: lane
        property var q: []
        property var cb: null
        property bool busy: false
        property bool dropNext: false
        readonly property bool active: lane.busy || lane.q.length > 0
        function run(args, cb, input) { lane.q = lane.q.concat([{ args: args, cb: cb || null, input: input === undefined ? null : String(input) }]); lane.pump(); }
        function pump() {
            if (lane.busy || proc.running || !lane.q.length) return;
            var j = lane.q[0];
            lane.q = lane.q.slice(1);
            lane.cb = j.cb;
            lane.busy = true;
            lane.dropNext = false;
            proc.input = j.input;
            proc.stdinEnabled = true;             // the secret goes in on stdin, never on the command line
            proc.command = ["python3", win.io].concat(j.args);
            proc.running = true;
        }
        function cancel() { lane.q = []; if (proc.running) { lane.dropNext = true; proc.running = false; } lane.cb = null; }
        function done(text) {
            var r = null;
            try { r = JSON.parse(String(text).trim().split("\n").pop()); } catch (e) { }
            if (!r || r.ok === undefined) r = { ok: false, silent: true, error: qsTr("That did not work.") };       // it ended without a word: what it did is not known
            var c = lane.cb;
            lane.cb = null;
            lane.busy = false;
            if (lane.dropNext) { lane.dropNext = false; Qt.callLater(lane.pump); return; }
            win.heed(r);
            try { if (c) c(r); else if (!r.ok && r.error) win.say(r.error); } catch (e2) { console.warn("[Mail] " + e2); }
            Qt.callLater(lane.pump);
        }
        Process {
            id: proc
            property var input: null
            onStarted: { proc.write(proc.input !== null ? proc.input : ""); proc.stdinEnabled = false; }
            stdout: StdioCollector { onStreamFinished: lane.done(this.text) }
            onExited: { if (lane.busy && lane.dropNext) { lane.busy = false; lane.dropNext = false; } Qt.callLater(lane.pump); }
        }
    }
    Lane { id: netLane }                     // the mail servers
    property alias net: netLane
    Lane { id: reading }                     // opening messages and attachments (not stuck behind a long sync)
    Lane { id: localLane }                   // this computer only
    property alias local: localLane
    Lane { id: peopleLane }                  // who wrote the open letter (this computer only)
    Lane { id: dialog }                      // the Open / Save dialogs (they wait for a person)
    Lane { id: authLane }                    // a Microsoft sign-in waiting for its code
    property alias auth: authLane

    // ══ START ═══════════════════════════════════════════════════════════════════════════════════
    // The shell reads Mail's settings a while after it starts, so push, reminders and scheduled mail work with the
    // window closed (Preferences ▸ When Mail is closed). Nothing touches the network until there is an account.
    Timer { id: bootT; interval: 20000; running: !win.booted; onTriggered: win.boot(null) }
    property bool booting: false
    property var bootQ: []
    function applyPrefs(r, withExtras) {
        var bad = !r || !r.ok ? (r && r.error ? String(r.error) : qsTr("Preferences couldn't be read.")) : "";
        if (!bad && Array.isArray(r.notes)) {
            for (var i = 0; i < r.notes.length; i++) {
                var s = r.notes[i];
                if (s && s.what === "prefs" && s.state !== "backup") { bad = win.storeWords(s); break; }
            }
        }
        if (!bad && r.ok && r.prefs && typeof r.prefs === "object" && Object.keys(r.prefs).length > 0) {
            win.prefs = Object.assign({}, win.prefs, r.prefs);
            win.prefsLoaded = true;
            win.prefsError = "";
        } else if (bad.length > 0) {
            win.prefsLoaded = false;
            win.prefsError = bad;
        } else if (r && r.ok) {
            win.prefsLoaded = true;
            win.prefsError = "";
        }
        if (withExtras && r && r.ok) {
            if (r.keyring !== undefined) win.keyring = r.keyring;
            win.hunspell = !!r.hunspell;
            win.dicts = r.dicts || [];
        }
    }
    function boot(then) {
        if (win.booted) { if (then) then(); return; }
        if (then) win.bootQ = win.bootQ.concat([then]);
        if (win.booting) return;
        win.booting = true;
        local.run(["prefs"], function (r) {
            win.applyPrefs(r, true);
            Bus.mailUnread = win.prefs.badge ? win.unreadTotal : 0;
        });
        local.run(["presets"], function (r) { if (r.ok) win.presets = r.presets; });
        local.run(["accounts"], function (r) {
            win.setStores(win.storesOf(r));
            if (r.ok && Array.isArray(r.accounts)) win.accounts = r.accounts;
            win.accounts.forEach(function (a) { local.run(["cachedfolders", a.id], function (f) { if (f.ok && !win.folders[a.id]) win.setFolders(a.id, f.folders); }); });
            win.loadLists();
            win.booted = true;
            win.booting = false;
            win.idleKey = win.accounts.map(function (a) { return a.id; }).join(",");
            var q = win.bootQ; win.bootQ = [];
            q.forEach(function (f) { f(); });
        });
    }
    function loadLists() {
        ["rules", "vip", "blocked", "templates", "searches"].forEach(function (n) { local.run(["kv", n], function (r) { if (r.ok) win[n] = win.onDisk[n] = r.value || []; }); });
        win.loadMarks();
        win.loadOutbox();
    }
    function loadOwn() {
        win.loadLists();
        local.run(["prefs"], function (r) { win.applyPrefs(r, false); });
        local.run(["contacts"], function (r) { if (r.ok) win.contacts = r.contacts; });
    }
    function firstOpen() {
        if (win.started) return;
        win.started = true;
        win.boot(function () {
            win.loadAccounts(true);                  // first: the window waits for this one (boot has read the preferences already)
            local.run(["prefs"], function (r) { win.applyPrefs(r, true); });
            win.loadDrafts();
            local.run(["contacts"], function (r) { if (r.ok) win.contacts = r.contacts; });
            mimeQ.running = true;
        });
    }
    function loadAccounts(pick) {
        local.run(["accounts"], function (r) {
            win.setStores(win.storesOf(r));
            if (!r.ok || !Array.isArray(r.accounts)) return;
            if (!(r.accounts || []).length && win.ownBad()) { win.accounts = []; win.idleKey = ""; win.acctId = ""; win.msgs = []; return; }    // damaged: the page says so
            win.accounts = r.accounts || [];
            win.idleKey = win.accounts.map(function (a) { return a.id; }).join(",");
            if (!win.accounts.length) { win.acctId = ""; win.msgs = []; if (win.sheet === "" && !win.fileOpen) win.openSheet("setup"); return; }
            if (pick || !win.curAcct) { win.acctId = win.accounts[0].id; win.folder = win.accounts.length > 1 ? "@all" : "INBOX"; }
            for (var i = 0; i < win.accounts.length; i++) win.loadFolders(win.accounts[i].id);
            win.openFolder(win.acctId, win.folder);
        });
    }
    function setFolders(aid, rows) {
        var f = Object.assign({}, win.folders);
        f[aid] = rows;
        win.folders = f;
        for (var i = 0; i < rows.length; i++) if (rows[i].use === "inbox") win.setUnread(aid, rows[i].unread || 0);
    }
    function setUnread(aid, n) { var u = Object.assign({}, win.inboxUnread); u[aid] = n; win.inboxUnread = u; }
    function loadFolders(aid) {
        net.run(["folders", aid], function (r) {
            if (!r.ok) { win.setConn(aid, "offline", r.error, 0); if (aid === win.acctId && !win.virtualFolder) win.listError = r.error; return; }
            win.setFolders(aid, r.folders);
        });
    }
    // how many of the letters kept here can not be read (-1: none of them, the folder itself or the helper)
    property int draftsBad: 0
    property int outboxBad: 0
    function badLetters(n) { return n === 0 ? "" : n < 0 ? qsTr("The messages kept here can't be read right now. They were left as they are.")
        : n === 1 ? qsTr("1 message kept here can't be read right now. It was left as it is.") : qsTr("%1 messages kept here can't be read right now. They were left as they are.").arg(n); }
    function loadDrafts() { local.run(["drafts"], function (r) { if (r.ok) win.drafts = r.drafts; win.draftsBad = r.ok ? r.bad || 0 : -1; if (win.draftsBad && win.folder === "@drafts") win.say(win.badLetters(win.draftsBad)); }); }
    property string marksBad: ""             // why the snoozes and reminders are not here: that is not "there are none" (T-0269)
    function loadMarks() { local.run(["marks"], function (r) { if (r.ok) win.marks = r; win.marksBad = r.ok ? "" : r.store ? r.error : qsTr("The snoozes and reminders can't be read right now."); }); }
    property var unsureTold: ({})            // scheduled letters about which it was said that nobody knows whether they went out
    function tellUnsure() {
        win.outbox.forEach(function (o) {
            if (!o.unsure || win.unsureTold[o.id]) return;
            win.unsureTold[o.id] = true;
            Bus.announceWith(qsTr("Did this message go out?"), (o.subject || qsTr("(no subject)")) + " — " + qsTr("Nobody confirmed it, so Mail does not send it again by itself. Look in Sent, then decide in Scheduled."), "Mail", "notification",
                             [{ text: qsTr("Open"), invoke: function () { Bus.mailOpen = true; win.firstOpen(); win.boot(function () { win.openFolder(win.acctId, "@scheduled"); }); } }], true, false);
        });
    }
    function loadOutbox() { local.run(["outbox"], function (r) { if (r.ok) { win.outbox = r.outbox; win.tellUnsure(); if (r.back) win.loadDrafts(); } win.outboxBad = r.ok ? r.bad || 0 : -1; if (win.outboxBad && win.folder === "@scheduled") win.say(win.badLetters(win.outboxBad)); }); }
    function setPref(k, v) {
        var p = Object.assign({}, win.prefs), was = p[k]; p[k] = v; win.prefs = p;
        var o = {}; o[k] = v;
        local.run(["setprefs", JSON.stringify(o)], function (r) {
            if (!r.ok) {
                win.say(r.error);
                if (win.prefs[k] === v) { var q = Object.assign({}, win.prefs); q[k] = was; win.prefs = q; if (k === "badge") Bus.mailUnread = was ? win.unreadTotal : 0; }
            } else { win.prefsLoaded = true; win.prefsError = ""; win.settled("prefs"); }
        });
        if (k === "badge") Bus.mailUnread = v ? win.unreadTotal : 0;
    }
    // The helper gets the list this one was made from too (from: a sheet that was open for a while has its own), and makes
    // the change to what is in the file by then. Sent on stdin so lists over 128 KB never hit Linux MAX_ARG_STRLEN.
    property var onDisk: ({})                // each list as the helper last gave it: what a refused change goes back to
    function saveList(name, v, from, done) {
        var was = win[name], ask = JSON.stringify(v), payload = JSON.stringify({ value: v, before: from || was });
        win[name] = v;
        local.run(["setkv", name, "-"], function (r) {
            if (!r.ok) win.say(r.error);
            if (r.ok) win.onDisk[name] = r.value || v;
            if (JSON.stringify(win[name]) === ask) win[name] = win.onDisk[name] || [];      // else changed again meanwhile
            if (r.ok) win.settled(name);
            if (r.ok && done) done();
        }, payload);
    }
    function settled(what) { if (win.stores.some(function (s) { return s.what === what; })) win.checkStores(); }
    Process {
        id: mimeQ
        command: ["xdg-mime", "query", "default", "x-scheme-handler/mailto"]
        stdout: StdioCollector {
            onStreamFinished: {
                var t = String(this.text).trim();
                win.defaultMailer = !t.length ? qsTr("None chosen") : /nyxus-mail/.test(t) ? qsTr("Nyxus Mail") : /thunderbird/i.test(t) ? qsTr("Thunderbird") : t.replace(/\.desktop$/, "");
            }
        }
    }

    // ══ ACCOUNTS ═══════════════════════════════════════════════════════════════════════════════
    function added(r) {
        win.closeSheet();
        win.say(r.secretIn === "keyring" ? qsTr("%1 is set up. The password is in the system keyring.").arg(r.account.email)
                : r.secretIn === "oauth" || r.account.auth === "oauth" ? qsTr("%1 is set up with Microsoft sign-in.").arg(r.account.email)
                : qsTr("%1 is set up. The password is kept in a private file only you can read.").arg(r.account.email));
        win.acctId = r.account.id;
        win.folder = "INBOX";
        win.loadAccounts(false);
    }
    function accountSaved(a) { win.closeSheet(); win.say(qsTr("Account saved")); win.loadAccounts(false); }
    function removeAccount(a) {
        ask.show({ title: qsTr("Remove %1 from Mail?").arg(a.email), body: qsTr("Its mail stays on the server and in other apps. Only this computer's copy and the saved password go."),
                   choices: [{ id: "rm", label: qsTr("Remove account"), forever: true }] }, function (id) {
            if (id !== "rm") return;
            net.run(["removeaccount", a.id], function (r) {
                if (!r.ok) { win.say(r.error); return; }
                win.closeSheet(); win.say(qsTr("Account removed"));
                var u = Object.assign({}, win.inboxUnread); delete u[a.id]; win.inboxUnread = u;
                win.loadAccounts(true);
            });
        });
    }
    function moveAccount(id, d) {
        var ids = win.accounts.map(function (a) { return a.id; }), i = ids.indexOf(id), j = i + d;
        if (i < 0 || j < 0 || j >= ids.length) return;
        ids.splice(i, 1); ids.splice(j, 0, id);
        local.run(["reorder", JSON.stringify(ids)], function (r) { if (r.ok) win.accounts = r.accounts; });
    }
    function acctMenu(a) {
        var i = win.accounts.indexOf(a);
        return [
            { label: qsTr("Inbox"), icon: "mail", action: function () { win.openFolder(a.id, "INBOX"); } },
            { label: qsTr("Check for new mail"), icon: "refresh", action: function () { win.syncInbox(a.id, true); win.loadFolders(a.id); } },
            { label: qsTr("Mark the Inbox as read"), icon: "check", enabled: (win.inboxUnread[a.id] || 0) > 0, action: function () { win.markFolderRead(a.id, "INBOX"); } },
            { label: qsTr("New folder…"), icon: "plus", action: function () { win.newFolder(a.id, ""); } },
            { separator: true },
            { label: qsTr("Rename…"), icon: "pen", action: function () { win.askText({ title: qsTr("Name this account"), label: qsTr("Shown in the list instead of %1").arg(a.email), text: a.label || "", accept: qsTr("Rename") }, function (t) { net.run(["editaccount", a.id, JSON.stringify({ label: String(t).trim() })], function (r) { if (r.ok) win.loadAccounts(false); else win.say(r.error); }); }); } },
            { label: qsTr("Colour"), icon: "brush", items: [0, 1, 2, 3, 4, 5, 6, 7].map(function (c) { return { label: [qsTr("Cyan"), qsTr("Copper"), qsTr("Violet"), qsTr("Azure"), qsTr("Gold"), qsTr("Plum"), qsTr("Green"), qsTr("Ember")][c], check: (a.colour || 0) === c, action: function () { local.run(["editaccount", a.id, JSON.stringify({ colour: c })], function () { win.loadAccounts(false); }); } }; }) },
            { label: qsTr("Move up"), icon: "up", enabled: i > 0, action: function () { win.moveAccount(a.id, -1); } },
            { label: qsTr("Move down"), icon: "down", enabled: i >= 0 && i < win.accounts.length - 1, action: function () { win.moveAccount(a.id, 1); } },
            { label: qsTr("Account settings…"), icon: "gear", action: function () { win.openAccount(a); } },
            { separator: true },
            { label: qsTr("Remove account…"), icon: "trash", danger: true, action: function () { win.removeAccount(a); } }
        ];
    }
    function openAccount(a) { win.setupPart().mode = "account"; win.setupPart().load(a); win.sheet = "account"; }

    // ══ FOLDERS AND THE LIST ════════════════════════════════════════════════════════════════════
    function openFolder(aid, name) {
        if (aid) win.acctId = aid;
        win.folder = name;
        win.sel = ({}); win.curKey = ""; win.body = null; win.bodyError = ""; win.bodyLoading = false; win.anchorIdx = -1; win.readOpen = false;
        win.serverResults = false; win.listError = ""; win.listLost = false;
        searchField.text = ""; win.query = "";
        if (name === "@drafts") { win.msgs = []; win.loadDrafts(); return; }
        if (name === "@all") { win.loadAll(true); return; }
        if (name === "@scheduled") { win.msgs = []; win.loadOutbox(); return; }
        if (name === "@snoozed" || name === "@followups") { win.msgs = []; win.loadMarks(); return; }
        if (name === "@vip") { win.localQuery({ fromAny: win.vip, everything: false }, name); return; }
        if (name === "@flagged") {
            var mids = Object.keys(win.marks.flags || {});
            local.run(["localsearch", JSON.stringify({ starred: true })], function (a) {
                local.run(["localsearch", JSON.stringify({ mids: mids.length ? mids : ["-"] })], function (b) {
                    if (win.folder !== "@flagged") return;
                    var seen = {}, out = [];
                    (a.messages || []).concat(b.messages || []).forEach(function (m) { var k = win.keyOf(m); if (!seen[k]) { seen[k] = true; out.push(m); } });
                    out.sort(function (x, y) { return y.date - x.date; });
                    win.msgs = out;
                });
            });
            return;
        }
        if (name.indexOf("@s:") === 0) { var s = win.searches[parseInt(name.substring(3), 10)]; if (s) { var q = ML.parseQuery(s.query, Date.now()); q.everything = !!q.everywhere; win.localQuery(q, name); } return; }
        local.run(["list", aid, name], function (r) {
            if (aid !== win.acctId || name !== win.folder || win.serverResults) return;
            win.listLost = !r.ok || !!r.lost;
            if (r.ok) win.msgs = win.tag(r.messages, aid, name);
        });
        win.sync();
    }
    function localQuery(q, name) {
        win.syncing = true;
        local.run(["localsearch", JSON.stringify(q)], function (r) {
            win.syncing = false;
            if (win.folder !== name) return;
            win.msgs = r.ok ? r.messages : [];
            if (r.more) win.say(qsTr("Showing the newest 1,000 — %1 more match").arg(r.more));
        });
    }
    function tag(rows, aid, name) { return (rows || []).map(function (m) { m.acct = aid; m.folder = name; return m; }); }
    function loadAll(alsoSync) {
        var all = [], left = win.accounts.length, lost = false;
        win.accounts.forEach(function (a) {
            local.run(["list", a.id, "INBOX"], function (r) {
                if (r.ok) all = all.concat(win.tag(r.messages, a.id, "INBOX"));
                lost = lost || !r.ok || !!r.lost;
                if (--left === 0 && win.folder === "@all" && !win.serverResults) { win.listLost = lost; all.sort(function (x, y) { return y.date - x.date; }); win.msgs = all; }
            });
            if (alsoSync) win.syncInbox(a.id, false);
        });
    }
    function sync() {
        if (!win.curAcct || win.virtualFolder) { if (win.folder === "@all") win.loadAll(true); return; }
        var aid = win.acctId, name = win.folder;
        win.syncing = true;
        net.run(["sync", aid, name], function (r) {
            win.syncing = false;
            if (aid !== win.acctId || name !== win.folder) { if (r.ok && name === "INBOX") win.afterInboxSync(aid, r, true); return; }
            if (!r.ok) { win.listError = r.error || qsTr("Couldn't reach the mail server."); win.setConn(aid, "offline", win.listError, 0); return; }
            win.listError = ""; win.listLost = false;
            win.syncedAt = Date.now();
            if (!win.serverResults) win.msgs = win.tag(r.messages, aid, name);
            if (name === "INBOX") win.afterInboxSync(aid, r, false);
            else win.loadFolders(aid);
            if (win.prefs.offline > 0) net.run(["prefetch", aid, name, String(win.prefs.offline)], function () { });
            win.afterList();
        });
    }
    // an Inbox was brought up to date (by opening it, push, the timer or a notification)
    function syncInbox(aid, loud) {
        net.run(["sync", aid, "INBOX"], function (r) {
            if (!r.ok) { win.setConn(aid, "offline", r.error, 0); if (loud) win.say(r.error); return; }
            win.afterInboxSync(aid, r, true);
        });
    }
    function afterInboxSync(aid, r, refreshView) {
        if (win.conn[aid] && win.conn[aid].state === "offline") win.setConn(aid, "online", "", 0);
        var n = 0;
        for (var i = 0; i < r.messages.length; i++) if (!r.messages[i].seen) n++;
        win.setUnread(aid, n);
        var fl = win.folders[aid];
        if (fl) win.folders = Object.assign({}, win.folders, (function () { var o = {}; o[aid] = fl.map(function (f) { return f.use === "inbox" ? Object.assign({}, f, { unread: n, total: r.total }) : f; }); return o; })());
        if (r.arrived && r.arrived.length) win.notifyNew(r.arrived.map(function (x) { return Object.assign({ account: aid, folder: "INBOX" }, x); }));
        if (r.ruled && r.ruled.length) win.loadFolders(aid);
        if (refreshView && Bus.mailOpen && !win.serverResults) {
            if (win.folder === "@all") win.loadAll(false);
            else if (win.acctId === aid && win.folder === "INBOX") win.msgs = win.tag(r.messages, aid, "INBOX");
        }
        win.afterList();
    }
    function afterList() {
        // a notification asked for this message: open it (and reply) once its list is here
        var p = win.pendingOpen;
        if (!p || win.acctId !== p.acct || win.folder !== p.folder) return;
        for (var i = 0; i < win.shown.length; i++) if (win.shown[i].uid === p.uid) { win.pendingOpen = null; win.selectAt(i, 0); if (p.then === "reply") win.withLetter(function () { win.reply(false); }); return; }
    }
    function checkAll() {
        if (win.acctsLost) { win.checkStores(); return; }
        if (!win.accounts.length) { win.openSheet("setup"); return; }
        if (win.folder === "@all") win.loadAll(true);
        else win.sync();
        for (var i = 0; i < win.accounts.length; i++) {
            var id = win.accounts[i].id;
            if (id !== win.acctId || win.folder !== "INBOX") win.syncInbox(id, false);
            win.loadFolders(id);
        }
    }
    // what the list shows: snoozed hidden, filter, search words, conversations
    readonly property var parsedQuery: ML.parseQuery(win.query, Date.now())
    readonly property bool threaded: win.prefs.threads && (win.folder.charAt(0) !== "@" || win.folder === "@all" || win.folder === "@vip")
    readonly property var shown: {
        var f = win.filter, out = [], src = win.virtualRows(), pq = win.parsedQuery, hasQ = win.query.trim().length > 0 && !win.serverResults;
        var threaded = win.threaded;
        var threads = {}, seenThread = {}, unreadIn = {}, sz = win.snoozedMids, fl = win.marks.flags || {}, mu = win.marks.muted || {};
        if (threaded) for (var t = 0; t < src.length; t++) { var k0 = (src[t].acct || "") + (src[t].thread || src[t].mid); threads[k0] = (threads[k0] || 0) + 1; if (!src[t].seen) unreadIn[k0] = true; }
        for (var i = 0; i < src.length; i++) {
            var m = src[i];
            if (sz[m.mid] && win.folder !== "@snoozed") continue;
            if (f === "unread" && m.seen) continue;
            if (f === "starred" && !m.flagged && fl[m.mid] === undefined) continue;
            if (f === "files" && !m.attach) continue;
            if (hasQ && !ML.matches(pq, m, win.vipSet)) continue;
            var tk = (m.acct || "") + (m.thread || m.mid);
            if (threaded && (m.thread || m.mid)) { if (seenThread[tk]) continue; seenThread[tk] = true; }
            out.push(Object.assign({ group: m.sortAt !== undefined ? win.groupOf(m.sortAt) : win.groupOf(m.date), count: threaded ? (threads[tk] || 1) : 1, threadUnread: !!unreadIn[tk],
                                     fcol: fl[m.mid] !== undefined ? fl[m.mid] : -1, muted: !!mu[m.thread || m.mid] || !!mu[m.mid], vipFrom: !!(m.from && win.vipSet[String(m.from.email).toLowerCase()]) }, m));
        }
        return out;
    }
    function virtualRows() {
        if (win.folder === "@drafts") return win.drafts.map(function (d) {
            return { uid: d.id, draftId: d.id, subject: d.subject || qsTr("(no subject)"), from: { name: qsTr("To: %1").arg(d.to || "—"), email: "" },
                     date: d.mtime || 0, seen: true, flagged: false, attach: (d.attachments || []).length > 0, snippet: (d.unsure ? qsTr("Nobody knows whether this went out.") + " " : "") + String(d.text || "").substring(0, 220), acct: d.account, folder: "@drafts" };
        });
        if (win.folder === "@scheduled") return win.outbox.map(function (d) {
            return { uid: d.id, outId: d.id, subject: d.subject || qsTr("(no subject)"), from: { name: qsTr("To: %1").arg(d.to || "—"), email: "" }, date: d.sendAt || 0, sortAt: d.sendAt || 0,
                     seen: true, attach: (d.attachments || []).length > 0, snippet: (d.unsure ? qsTr("Nobody knows whether this went out.") + " " : d.error ? qsTr("Didn't go: %1 — trying again.").arg(d.error) + " " : qsTr("Goes %1. ").arg(win.whenWords(d.sendAt * 1000))) + String(d.text || "").substring(0, 160),
                     acct: d.account, folder: "@scheduled", sched: d };
        });
        if (win.folder === "@snoozed") return (win.marks.snooze || []).map(function (s) {
            return { uid: s.uid, mid: s.mid, subject: s.subject, from: s.from, date: s.until, sortAt: s.until, seen: true, snippet: qsTr("Back %1").arg(win.whenWords(s.until * 1000)), acct: s.acct, folder: s.folder, snz: s };
        });
        if (win.folder === "@followups") return (win.marks.remind || []).map(function (r) {
            return { uid: r.uid, mid: r.mid, subject: r.subject, from: r.from && r.from.email ? r.from : { name: qsTr("To: %1").arg(r.to || ""), email: "" }, date: r.until, sortAt: r.until, seen: !r.told,
                     snippet: r.kind === "noreply" ? qsTr("Reminds you %1 if nobody has answered").arg(win.whenWords(r.until * 1000)) : qsTr("Reminder %1").arg(win.whenWords(r.until * 1000)),
                     acct: r.acct, folder: r.folder || "@followups", rem: r };
        });
        return win.msgs;
    }
    // the row of the open letter: its own, or the one its conversation stands under
    readonly property int curRow: {
        if (!win.curKey.length) return -1;
        for (var i = 0; i < win.shown.length; i++) if (win.keyOf(win.shown[i]) === win.curKey) return i;
        var m = win.threaded ? win.inThread : null;
        if (m) for (i = 0; i < win.shown.length; i++) if (win.shown[i].acct === m.acct && (win.shown[i].thread || win.shown[i].mid) === (m.thread || m.mid)) return i;
        return -1;
    }
    readonly property var inThread: { for (var i = 0; i < win.msgs.length; i++) if ((win.msgs[i].thread || win.msgs[i].mid) && win.keyOf(win.msgs[i]) === win.curKey) return win.msgs[i]; return null; }
    readonly property var curMsg: {
        var row = win.curRow < 0 ? null : win.shown[win.curRow], fl = win.marks.flags || {};
        if (!row && win.openRow && win.curKey.length && win.keyOf(win.openRow) === win.curKey) {      // from another folder, or the filter dropped it once it was read
            var o = win.openRow, mu = win.marks.muted || {};
            return Object.assign({ count: 1, threadUnread: false }, o, { fcol: fl[o.mid] !== undefined ? fl[o.mid] : -1, muted: !!mu[o.thread || o.mid] || !!mu[o.mid], vipFrom: !!(o.from && win.vipSet[String(o.from.email).toLowerCase()]) });
        }
        if (!row || win.keyOf(row) === win.curKey) return row;
        return Object.assign({}, row, { fcol: fl[win.inThread.mid] !== undefined ? fl[win.inThread.mid] : -1 }, win.inThread);
    }
    readonly property var selRows: { var a = []; for (var i = 0; i < win.shown.length; i++) if (win.sel[win.keyOf(win.shown[i])]) a.push(win.shown[i]); return a; }
    readonly property var targets: (win.selRows.length ? win.selRows : (win.curMsg ? [win.curMsg] : [])).filter(function (m) { return m.folder.charAt(0) !== "@" && m.acct !== "@file"; })
    // one-surface-1212: the open list's messages by the day they arrived, past seven days, today last (the rail's drawing)
    readonly property var weekCounts: {
        var out = [0, 0, 0, 0, 0, 0, 0], d0 = new Date(); d0.setHours(0, 0, 0, 0);
        var t0 = d0.getTime() / 1000;
        for (var i = 0; i < win.msgs.length; i++) {
            var k = Math.floor(((win.msgs[i].date || 0) - t0) / 86400);
            if (k >= -6 && k <= 0) out[6 + k]++;
        }
        return out;
    }
    readonly property int weekTotal: { var n = 0; for (var i = 0; i < 7; i++) n += win.weekCounts[i]; return n; }
    readonly property string weekNote: {
        return win.weekTotal === 0 ? qsTr("Nothing new this week") : win.weekTotal === 1 ? qsTr("1 message this week") : qsTr("%1 messages this week").arg(win.weekTotal);
    }
    // T-0264: the day and the week the pictures are drawn against; it moves on while the window is open
    property real nowMs: Date.now()
    Timer { interval: 60000; repeat: true; triggeredOnStart: true; running: Bus.mailOpen; onTriggered: win.nowMs = Date.now() }
    onMsgsChanged: win.nowMs = Date.now()
    readonly property bool hasMail: win.accounts.length > 0 || win.fileOpen
    // a message told somewhere beside the list: chosen in the list when it stands there, opened by itself when it does not
    function showRow(m) {
        var k = win.keyOf(m);
        for (var i = 0; i < win.shown.length; i++) if (win.keyOf(win.shown[i]) === k) { win.selectAt(i, 0); return; }
        win.sel = ({}); win.openMsg(m); win.takeKeys();
    }
    function folderWord(m) { var fl = win.folders[m.acct] || []; for (var i = 0; i < fl.length; i++) if (fl[i].name === m.folder) return fl[i].label; return ""; }
    // every letter from the address of the open one that is kept on this computer (the same local search the search box uses)
    property var fromHere: ({ email: "", rows: [], ready: false })
    readonly property string fromEmail: win.body && win.body.from && win.body.acct !== "@file" ? String(win.body.from.email || "").toLowerCase() : ""
    onFromEmailChanged: { win.fromHere = { email: win.fromEmail, rows: [], ready: false }; peopleLane.q = []; if (win.fromEmail.length) peopleT.restart(); else peopleT.stop(); }
    Timer {
        id: peopleT
        interval: 200
        onTriggered: {
            var who = win.fromEmail;
            peopleLane.run(["localsearch", JSON.stringify({ from: [who] })], function (r) {
                if (who !== win.fromEmail || !r.ok || !Array.isArray(r.messages)) return;
                win.fromHere = { email: who, ready: true, rows: r.messages.filter(function (m) { return !!m.from && String(m.from.email || "").toLowerCase() === who; }) };
            });
        }
    }
    readonly property int unreadHere: { var n = 0; for (var i = 0; i < win.msgs.length; i++) if (!win.msgs[i].seen) n++; return n; }
    function threadOf(m) {
        if (!m || !win.prefs.threads) return [];
        var tk = m.thread || m.mid, out = [];
        for (var i = 0; i < win.msgs.length; i++) if ((win.msgs[i].thread || win.msgs[i].mid) === tk && win.msgs[i].acct === m.acct) out.push(win.msgs[i]);
        out.sort(function (a, b) { return win.prefs.threadOrder === "oldest" ? a.date - b.date : b.date - a.date; });
        return out;
    }
    function selectAt(i, mods) {
        if (i < 0 || i >= win.shown.length) return;
        var m = win.shown[i], k = win.keyOf(m);
        if (mods & Qt.ControlModifier) {
            var s = Object.assign({}, win.sel);
            if (s[k]) delete s[k]; else s[k] = true;
            if (win.curRow >= 0 && !Object.keys(win.sel).length) s[win.keyOf(win.shown[win.curRow])] = true;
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
        win.openRow = m;
        win.afterOpen = null;
        win.bodyLoading = false;                 // of the letter before: its answer is not waited for any more
        if (m.folder === "@drafts") { win.body = null; win.editDraft(m.draftId); return; }
        if (m.folder === "@scheduled") { win.body = null; return; }
        if (m.folder === "@followups" && !m.uid) { win.body = null; return; }
        win.showRemote = win.prefs.remote === "show";
        win.original = false;
        if (win.prefs.pane === "off") win.readOpen = true;
        win.loadBody(m);
    }
    function loadBody(m) {
        win.bodyLoading = true;
        win.bodyError = "";
        var k = win.keyOf(m);
        reading.run(["body", m.acct, m.folder, String(m.uid), win.showRemote ? "1" : "0"], function (r) {
            if (win.curKey !== k) return;
            win.bodyLoading = false;
            if (!r.ok) { win.afterOpen = null; win.body = null; win.bodyError = r.error || qsTr("That message couldn't be opened."); return; }
            r.acct = m.acct; r.folderName = m.folder; r.key = k;
            win.body = r;
            if (!m.seen && win.prefs.markRead >= 0) { if (win.prefs.markRead === 0) win.flag([m], "seen", true, true); else readT.restart(); }
            if (r.text && !m.snippet) win.patch([m], function (x) { x.snippet = r.text.replace(/\s+/g, " ").substring(0, 220); });
            win.opened(k);
        });
    }
    function opened(k) { var a = win.afterOpen; win.afterOpen = null; if (a && a.key === k) a.act(); }
    // The letter on the page, or null: while another one is being opened, `body` still holds the one before it, and with
    // several chosen the page shows none. What answers, forwards, prints or saves asks here (T-0269).
    function letter() { var b = win.body; return b && !win.bodyLoading && b.key === win.curKey && win.selRows.length < 2 ? b : null; }
    // act() on the chosen letter: now, or as soon as it is open. Choosing another one meanwhile calls it off.
    function withLetter(act) {
        if (win.letter()) act();
        else if (win.selRows.length > 1) win.say(qsTr("Choose one message for that."));
        else if (win.bodyLoading) win.afterOpen = { key: win.curKey, act: act };
        else {                                   // chosen, but the page holds another letter or none: it is opened first
            var m = win.curMsg;
            if (!m || !m.uid || m.acct === "@file" || m.folder === "@drafts" || m.folder === "@scheduled") return;
            win.openMsg(m);
            win.afterOpen = { key: win.curKey, act: act };
        }
    }
    Timer { id: readT; interval: Math.max(1, win.prefs.markRead * 1000); onTriggered: { var m = win.curMsg; if (m && !m.seen) win.flag([m], "seen", true, true); } }
    // A saved message (.eml) with no account set up: the reading pane alone, in place of the welcome.
    readonly property bool fileOpen: !win.accounts.length && win.curKey.indexOf("@file:") === 0
    function closeFile() { win.curKey = ""; win.body = null; win.bodyError = ""; win.bodyLoading = false; win.readOpen = false; win.takeKeys(); }
    function openEmlPath(p) {
        if (!win.accounts.length && win.sheet === "setup" && !win.setupPart().busy) win.closeSheet();       // it would lie over the message
        win.curKey = "@file:" + p + ":0";
        win.openRow = null; win.afterOpen = null;
        win.bodyLoading = true; win.bodyError = ""; win.showRemote = false; win.original = false;
        if (win.prefs.pane === "off") win.readOpen = true;
        var key = win.curKey;
        reading.run(["openeml", p], function (r) {
            if (win.curKey !== key) return;          // closed, or something else opened meanwhile
            win.bodyLoading = false;
            if (!r.ok && win.fileOpen) { win.closeFile(); win.say(r.error); return; }       // back to the welcome, which says why
            if (!r.ok) { win.body = null; win.bodyError = r.error; return; }
            r.acct = "@file"; r.folderName = r.path; r.uid = 0; r.key = key;
            win.body = r;
            win.say(qsTr("Opened “%1” from a file").arg(String(r.path).split("/").pop()));
            win.opened(key);
        });
    }
    function openEml() { dialog.run(["pickeml"], function (r) { if (r.ok && r.path) win.openEmlPath(r.path); else if (r.error) win.say(r.error); }); }

    // ══ ACTIONS ═════════════════════════════════════════════════════════════════════════════════
    function patch(rows, fn) {
        var keys = {};
        rows.forEach(function (m) { keys[win.keyOf(m)] = true; });
        var one = function (m) { if (!keys[win.keyOf(m)]) return m; var c = Object.assign({}, m); fn(c); return c; };
        win.msgs = win.msgs.map(one);
        if (win.openRow) win.openRow = one(win.openRow);
        if (win.fromHere.rows.some(function (m) { return keys[win.keyOf(m)]; })) win.fromHere = Object.assign({}, win.fromHere, { rows: win.fromHere.rows.map(one) });
    }
    function drop(rows) {
        var keys = {};
        rows.forEach(function (m) { keys[win.keyOf(m)] = true; });
        var idx = -1;
        for (var i = 0; i < win.shown.length; i++) if (keys[win.keyOf(win.shown[i])]) { idx = i; break; }
        if (idx < 0 && keys[win.curKey]) idx = win.curRow;
        win.msgs = win.msgs.filter(function (m) { return !keys[win.keyOf(m)]; });
        if (win.fromHere.rows.some(function (m) { return keys[win.keyOf(m)]; })) win.fromHere = Object.assign({}, win.fromHere, { rows: win.fromHere.rows.filter(function (m) { return !keys[win.keyOf(m)]; }) });
        win.sel = ({});
        if (keys[win.curKey]) {
            win.curKey = ""; win.body = null; win.bodyLoading = false;
            if (idx >= 0 && win.shown.length && win.prefs.pane !== "off") Qt.callLater(function () { win.selectAt(Math.min(idx, win.shown.length - 1), 0); });
            else win.readOpen = false;
        }
    }
    function byAcctFolder(rows) {
        var g = {};
        rows.forEach(function (m) { var k = m.acct + "\u0001" + m.folder; (g[k] = g[k] || []).push(m); });
        return g;
    }
    function flag(rows, which, on, quiet) {
        rows = rows.filter(function (m) { return m.folder.charAt(0) !== "@" && m.acct !== "@file"; });
        if (!rows.length) return;
        win.patch(rows, function (m) { m[which] = on; });
        var g = win.byAcctFolder(rows);
        Object.keys(g).forEach(function (k) {
            var p = k.split("\u0001");
            if (which === "seen" && p[1] === "INBOX") win.setUnread(p[0], Math.max(0, (win.inboxUnread[p[0]] || 0) + (on ? -g[k].length : g[k].length)));
            net.run(["flag", p[0], p[1], g[k].map(function (m) { return m.uid; }).join(","), on ? "+" : "-", which], function (r) {
                if (!r.ok) { win.say(r.error); win.patch(g[k], function (m) { m[which] = !on; }); }
                else if (which === "seen") win.loadFolders(p[0]);
            });
        });
        if (!quiet) win.say(which === "seen" ? (on ? qsTr("Marked as read") : qsTr("Marked as unread")) : (on ? qsTr("Starred") : qsTr("Star removed")));
    }
    function toggleRead() { var t = win.targets; if (t.length) win.flag(t, "seen", !t[0].seen, false); }
    function toggleStar() { var t = win.targets; if (t.length) win.flag(t, "flagged", !t[0].flagged, false); }
    function markFolderRead(aid, name) {
        net.run(["flagall", aid, name, "+", "seen"], function (r) {
            if (!r.ok) { win.say(r.error); return; }
            if (win.acctId === aid && win.folder === name) win.msgs = win.msgs.map(function (m) { return m.seen ? m : Object.assign({}, m, { seen: true }); });
            if (name === "INBOX") win.setUnread(aid, 0);
            win.loadFolders(aid);
            win.say(qsTr("All marked as read"));
        });
    }
    function move(rows, dest, verb) { win.moveEach(rows, function () { return dest; }, verb); }
    // Every message goes to the folder its OWN account has for it: destOf(account) names that, "" = it has none, and then
    // its messages stay where they are. `verb`: what to say, or a function of how many went. -> how many went.
    function moveEach(rows, destOf, verb) {
        rows = rows.filter(function (m) { return m.folder.charAt(0) !== "@" && m.acct !== "@file"; });
        var lies = rows.length ? win.folderNameLabel(rows[0].acct, rows[0].folder) : "", all = rows.length;
        rows = rows.filter(function (m) { return m.folder !== destOf(m.acct); });
        if (!rows.length && all) win.say(all === 1 ? qsTr("It is in %1 already").arg(lies) : qsTr("They are in %1 already").arg(lies));
        var stay = rows.filter(function (m) { return !destOf(m.acct); }).length;
        rows = rows.filter(function (m) { return !!destOf(m.acct); });
        if (!rows.length) return 0;
        var g = win.byAcctFolder(rows), first = win.folderNameLabel(rows[0].acct, destOf(rows[0].acct));
        win.drop(rows);
        var label = typeof verb === "function" ? verb(rows.length) : verb || (rows.length === 1 ? qsTr("Moved to %1").arg(first) : qsTr("%1 messages moved to %2").arg(rows.length).arg(first));
        var u = win.offerUndo(label, Object.keys(g).length, "box");
        Object.keys(g).forEach(function (k) {
            var p = k.split("\u0001");
            net.run(["move", p[0], p[1], g[k].map(function (m) { return m.uid; }).join(","), destOf(p[0])], function (r) {
                win.undoAdd(u, p[0], r);
                if (!r.ok) { win.say(r.error); win.sync(); return; }
                win.loadFolders(p[0]);
            });
        });
        win.say(!stay ? label : label + " · " + (stay === 1 ? qsTr("1 stayed: its account has no such folder") : qsTr("%1 stayed: their account has no such folder").arg(stay)));
        return rows.length;
    }
    // ── Undo for Delete / Archive / Junk / Move (Q-039a D4) ──
    // The last one can be taken back for 10 s: the Undo button on the bar, or Ctrl+Z. The server tells each move's new
    // UIDs (COPYUID) and the Message-IDs, so exactly those messages go back to where they were, and nothing else moves.
    property var moveUndo: null              // { label, icon, ops: [{acct, from, to, rec: the move record}], waiting, want }
    property int moveUndoLeft: 0
    function offerUndo(label, groups, icon) {
        var u = { label: String(label || ""), icon: icon || "box", ops: [], waiting: groups, want: false };
        win.moveUndo = u;
        win.moveUndoLeft = 10;
        moveUndoT.restart();
        return u;
    }
    function undoAdd(u, aid, r) {
        if (!u) return;
        u.waiting--;
        // Q-039f D4: the whole record goes to unmove (COPYUID UIDs, the destination's UIDNEXT/UIDVALIDITY before the
        // move, each message's fingerprint), so only the exact messages this move made come back, never a look-alike
        if (r && r.ok && r.to && r.from && ((r.back && r.back.length) || (r.fp && r.fp.length && r.uidnext > 0)))
            u.ops.push({ acct: aid, from: r.from, to: r.to, rec: { back: r.back || [], mids: r.mids || [], fp: r.fp || [], uidnext: r.uidnext || 0, uidvalidity: r.uidvalidity || 0 } });
        if (u.waiting <= 0 && u.want) win.runMoveUndo(u);
    }
    function undoMove() {
        var u = win.moveUndo;
        if (!u) return false;
        moveUndoT.stop();
        win.moveUndo = null;
        win.moveUndoLeft = 0;
        if (u.waiting > 0) { u.want = true; win.say(qsTr("Undoing…")); return true; }   // the move is still on its way: undo as soon as it lands
        win.runMoveUndo(u);
        return true;
    }
    // D4b: "Undone" only when every message really came back; a partial or empty result says so in plain words.
    function undoWords(moved, missing, bad, where) {
        if (moved > 0 && missing === 0 && !bad.length) return qsTr("Undone: back in %1").arg(where);
        if (moved > 0) return qsTr("Only %1 of %2 came back to %3: the rest was moved or deleted after you moved it.").arg(moved).arg(moved + missing).arg(where);
        return bad.length ? bad : qsTr("Nothing came back: those messages were moved or deleted after you moved them.");
    }
    function runMoveUndo(u) {
        if (!u.ops.length) { win.say(qsTr("That can't be undone any more.")); win.sync(); return; }
        var left = u.ops.length, bad = "", moved = 0, missing = 0, places = {};
        u.ops.forEach(function (op) { places[win.folderNameLabel(op.acct, op.from)] = true; });
        // one folder: name it; messages from several folders: say so, never just the first one (Gate 2 r1 nit)
        var where = Object.keys(places).length === 1 ? Object.keys(places)[0] : qsTr("their folders");
        win.say(qsTr("Undoing…"));
        u.ops.forEach(function (op) {
            // how many this op should bring back: an op that fails without a count still counts as missing
            var want = Math.max(op.rec.fp.length, op.rec.back.length, op.rec.mids.length);
            net.run(["unmove", op.acct, op.to, op.from, JSON.stringify(op.rec)], function (r) {
                var got = (r && r.ok) ? (r.moved || 0) : 0;
                moved += got;
                missing += (r && typeof r.missing === "number") ? Math.max(r.missing, want - got) : Math.max(0, want - got);
                if (!(r && r.ok)) bad = (r && r.error) || qsTr("That can't be undone any more.");
                win.loadFolders(op.acct);
                if (--left === 0) { win.say(win.undoWords(moved, missing, bad, where)); win.sync(); }
            });
        });
    }
    Timer { id: moveUndoT; interval: 1000; repeat: true; onTriggered: { win.moveUndoLeft--; if (win.moveUndoLeft <= 0) { stop(); win.moveUndo = null; } } }
    function fmtStamp(ts, f) { return ts > 0 ? Qt.formatDateTime(new Date(ts * 1000), f) : ""; }
    function folderNameLabel(aid, name) { var fl = win.folders[aid] || []; for (var i = 0; i < fl.length; i++) if (fl[i].name === name) return fl[i].label; return name; }
    function useFolder(aid, use) { var fl = win.folders[aid] || []; for (var i = 0; i < fl.length; i++) if (fl[i].use === use) return fl[i].name; return ""; }
    function archiveOf(aid) { return win.useFolder(aid, "archive") || win.useFolder(aid, "all"); }
    function archive(rows) {
        var t = rows || win.targets;
        if (!t.length) return;
        if (!t.some(function (m) { return !!win.archiveOf(m.acct); })) { win.say(qsTr("This account has no Archive folder. Use Move instead.")); return; }
        win.moveEach(t, win.archiveOf, function (n) { return n === 1 ? qsTr("Archived") : qsTr("%1 messages archived").arg(n); });
    }
    function allJunk(rows) { return rows.length > 0 && rows.every(function (m) { return m.folder === win.useFolder(m.acct, "junk"); }); }      // where they lie, not what the list shows
    function junk(rows) {
        var t = rows || win.targets;
        if (!t.length) return;
        if (!t.some(function (m) { return !!win.useFolder(m.acct, "junk"); })) { win.say(qsTr("This account has no Junk folder.")); return; }
        if (win.allJunk(t)) { win.move(t, "INBOX", qsTr("Not junk — moved to the Inbox")); return; }
        win.moveEach(t, function (aid) { return win.useFolder(aid, "junk"); }, qsTr("Moved to Junk"));
    }
    // rows: the letters a menu was opened on; without them, what is chosen
    function trash(rows) {
        var c = rows ? rows[0] : win.curMsg;     // a letter opened from the side is none of these lists' own
        if ((win.folder === "@drafts" || win.folder === "@scheduled") && (!c || c.folder === win.folder)) {
            if (!c) return;
            var isD = win.folder === "@drafts";
            ask.show({ title: isD ? qsTr("Delete this draft?") : qsTr("Cancel this scheduled message?"), body: isD ? qsTr("The unsent message will be gone.") : qsTr("It won't be sent. It goes back to Drafts."),
                       choices: [{ id: "del", label: isD ? qsTr("Delete draft") : qsTr("Don't send it"), forever: isD }], defaultId: isD ? "" : "del" }, function (id) {
                if (id !== "del") return;
                if (isD) { local.run(["dropdraft", c.draftId], function () { win.loadDrafts(); }); }
                else win.unschedule(c.sched, false);
                if (win.curKey === win.keyOf(c)) win.curKey = "";
            });
            return;
        }
        if (win.folder === "@followups" && (!c || c.rem)) { if (c) (rows || [c]).forEach(function (m) { if (m.rem) win.dropReminder(m.rem); }); return; }
        if (win.folder === "@snoozed" && (!c || c.snz)) { if (c) win.unsnooze(rows || [c]); return; }
        var t = rows ? rows.filter(function (m) { return m.folder.charAt(0) !== "@" && m.acct !== "@file"; }) : win.targets;
        if (!t.length) return;
        // Decided for each account's folder on its own (audit A9, 2026-12-21). One answer used to be taken from the first
        // message for all of them: with mail of two accounts selected, the second one's could be destroyed unasked.
        var g = win.byAcctFolder(t), keys = Object.keys(g);
        var gone = keys.filter(function (k) { var p = k.split("\u0001"); return win.noWayBack(p[0], p[1]); });
        var kept = keys.filter(function (k) { return gone.indexOf(k) < 0; });
        var count = function (ks) { return ks.reduce(function (n, k) { return n + g[k].length; }, 0); };
        var nGone = count(gone), nKept = count(kept);
        var go = function () {
            win.drop(t);
            var moved = nKept === 1 ? qsTr("Moved to Trash") : qsTr("%1 messages moved to Trash").arg(nKept);
            var u = kept.length ? win.offerUndo(moved, kept.length, "trash") : null;   // "delete for good" asked first; it can't come back
            keys.forEach(function (k) {
                var p = k.split("\u0001"), forever = gone.indexOf(k) >= 0;
                var args = ["trash", p[0], p[1], g[k].map(function (m) { return m.uid; }).join(",")];
                net.run(forever ? args.concat(["--forever"]) : args, function (r) {
                    if (u && !forever) win.undoAdd(u, p[0], r);
                    // refused (the account turned out to have no Trash): the message comes back with the sync, and with
                    // the fresh folder list the next Delete asks about it
                    if (!r.ok) { win.say(r.error); win.sync(); if (!r.needsForever) return; }
                    win.loadFolders(p[0]);
                });
            });
            win.say(!nGone ? moved : nKept ? qsTr("%1 moved to Trash, %2 deleted for good").arg(nKept).arg(nGone)
                    : nGone === 1 ? qsTr("Deleted for good") : qsTr("%1 messages deleted for good").arg(nGone));
        };
        if (!nGone) { go(); return; }
        // whose mail it is: every account by name, with how many of its messages
        var whose = function (ks) {
            var n = {};
            ks.forEach(function (k) { var id = k.split("\u0001")[0]; n[id] = (n[id] || 0) + g[k].length; });
            return Object.keys(n).map(function (id) { return qsTr("%1 (%2)").arg(win.acctName(win.acctById(id)) || id).arg(n[id]); }).join(", ");
        };
        var binless = gone.filter(function (k) { return !win.useFolder(k.split("\u0001")[0], "trash"); }).length;
        ask.show({ title: nGone === 1 ? qsTr("Delete this message for good?") : qsTr("Delete %1 messages for good?").arg(nGone),
                   body: !binless ? qsTr("They are in Trash already, so they will be removed from the server and can't be brought back.")
                         : binless === gone.length ? qsTr("There is no Trash folder for them, so they will be removed from the server and can't be brought back.")
                         : qsTr("They are in Trash already or have no Trash folder, so they will be removed from the server and can't be brought back."),
                   detail: qsTr("Deleted for good: %1").arg(whose(gone)) + (nKept ? "\n" + qsTr("Moved to Trash: %1").arg(whose(kept)) : ""),
                   choices: [{ id: "del", label: qsTr("Delete for good"), forever: true }], defaultId: "del" }, function (id) { if (id === "del") go(); });
    }
    // Would Delete remove a message of this folder for good? In its account's own Trash, and in an account without one.
    // While the folder list is not here yet nothing is promised: the helper refuses if there is no Trash to move it to.
    function noWayBack(aid, folder) {
        var bin = win.useFolder(aid, "trash");
        return bin ? folder === bin : (win.folders[aid] || []).length > 0;
    }
    function emptyFolder(aid, f) {
        ask.show({ title: qsTr("Empty %1?").arg(f.label), body: qsTr("Every message in it is removed from the server for good."), choices: [{ id: "go", label: qsTr("Empty %1").arg(f.label), forever: true }] }, function (id) {
            if (id !== "go") return;
            net.run(["empty", aid, f.name], function (r) {
                if (!r.ok) { win.say(r.error); return; }
                if (win.acctId === aid && win.folder === f.name) win.msgs = [];
                win.loadFolders(aid);
                win.say(qsTr("%1 is empty").arg(f.label));
            });
        });
    }
    function newFolder(aid, parent) {
        win.askText({ title: parent ? qsTr("New folder in %1").arg(win.folderNameLabel(aid, parent)) : qsTr("New folder"), label: qsTr("Name"), accept: qsTr("Create") }, function (t) {
            t = String(t || "").trim();
            if (!t.length) return;
            var fl = win.folders[aid] || [], delim = "/";
            for (var i = 0; i < fl.length; i++) if (fl[i].delim) { delim = fl[i].delim; break; }
            net.run(["mkfolder", aid, parent ? parent + delim + t : t], function (r) { if (r.ok) { win.loadFolders(aid); win.say(qsTr("Folder “%1” made").arg(t)); } else win.say(r.error); });
        });
    }
    function renameFolder(aid, f) {
        win.askText({ title: qsTr("Rename %1").arg(f.label), label: qsTr("New name"), text: f.label, accept: qsTr("Rename") }, function (t) {
            t = String(t || "").trim();
            if (!t.length || t === f.label) return;
            var to = f.delim && f.name.indexOf(f.delim) >= 0 ? f.name.substring(0, f.name.lastIndexOf(f.delim) + 1) + t : t;
            net.run(["renfolder", aid, f.name, to], function (r) { if (r.ok) { win.loadFolders(aid); if (win.folder === f.name) win.openFolder(aid, to); } else win.say(r.error); });
        });
    }
    function deleteFolder(aid, f) {
        ask.show({ title: qsTr("Delete the folder %1?").arg(f.label), body: qsTr("The folder and every message in it are removed from the server."), choices: [{ id: "go", label: qsTr("Delete folder"), forever: true }] }, function (id) {
            if (id !== "go") return;
            net.run(["rmfolder", aid, f.name], function (r) { if (r.ok) { if (win.folder === f.name) win.openFolder(aid, "INBOX"); win.loadFolders(aid); win.say(qsTr("Folder deleted")); } else win.say(r.error); });
        });
    }
    function folderMenu(aid, f) {
        var special = !!f.use;
        return [
            { label: qsTr("Open"), icon: win.folderGlyph(f.use), action: function () { win.openFolder(aid, f.name); } },
            { label: qsTr("Mark all as read"), icon: "check", enabled: (f.unread || 0) > 0, action: function () { win.markFolderRead(aid, f.name); } },
            { label: qsTr("New folder inside…"), icon: "plus", action: function () { win.newFolder(aid, f.name); } },
            { label: qsTr("Rename…"), icon: "pen", enabled: !special, action: function () { win.renameFolder(aid, f); } },
            { separator: true },
            { label: qsTr("Empty %1…").arg(f.label), icon: "trash", danger: true, enabled: f.use === "trash" || f.use === "junk", action: function () { win.emptyFolder(aid, f); } },
            { label: qsTr("Delete folder…"), icon: "trash", danger: true, enabled: !special, action: function () { win.deleteFolder(aid, f); } }
        ];
    }
    function moveMenuRows(rows) {
        if (!rows.length) return [];
        var aid = rows[0].acct, fl = win.folders[aid] || [], out = [];
        fl.forEach(function (f) {
            if (f.name === rows[0].folder) return;
            out.push({ label: (f.depth ? "    ".repeat(f.depth) : "") + f.label, icon: win.folderGlyph(f.use), action: function () { win.moveEach(rows, function (id) { return win.sameFolder(id, aid, f); }); } });
        });
        return out;
    }
    // The folder of account `id` that is what `f` is in account `aid`: the same kind (Archive, Junk ...), or the same name.
    function sameFolder(id, aid, f) {
        if (id === aid) return f.name;
        if (f.use) return win.useFolder(id, f.use);
        return (win.folders[id] || []).some(function (x) { return x.name === f.name; }) ? f.name : "";
    }
    function allFolderNames() { var fl = win.folders[win.acctId] || (win.accounts.length ? win.folders[win.accounts[0].id] : []) || []; return fl.filter(function (f) { return f.use !== "inbox"; }).map(function (f) { return f.name; }); }
    function folderGlyph(use) { return ({ inbox: "mail", drafts: "pen", sent: "share", archive: "box", junk: "warn", trash: "trash", all: "layers", flagged: "star", important: "bolt", localdrafts: "pen" })[use] || "folder"; }

    // marks: colour flags, mute, snooze, reminders (kept on this computer)
    function setMark(o, then) { local.run(["setmark", JSON.stringify(o)], function (r) { if (r.ok) { win.marks = r; win.marksBad = ""; if (then) then(); } else win.say(r.error); }); }
    function brief(m) { return { mid: m.mid, acct: m.acct, folder: m.folder, uid: m.uid, subject: m.subject, from: m.from }; }
    function colourFlag(rows, c) {
        rows = rows.filter(function (m) { return m.mid; });
        if (!rows.length) return;
        win.setMark(c < 0 ? { op: "unflag", mids: rows.map(function (m) { return m.mid; }) } : { op: "flag", colour: c, mids: rows.map(function (m) { return m.mid; }) });
        win.say(c < 0 ? qsTr("Flag removed") : qsTr("Flagged %1").arg(win.flagName(c)));
    }
    function flagMenu(rows) {
        var out = [0, 1, 2, 3, 4, 5, 6].map(function (c) { return { label: win.flagName(c), icon: "star", check: rows.length === 1 && (win.marks.flags || {})[rows[0].mid] === c, action: function () { win.colourFlag(rows, c); } }; });
        out.push({ separator: true });
        out.push({ label: qsTr("Clear flag"), icon: "x", action: function () { win.colourFlag(rows, -1); } });
        return out;
    }
    function snooze(rows, ms) {
        rows = rows.filter(function (m) { return m.mid; });
        if (!rows.length) return;
        var mids = rows.map(function (m) { return m.mid; });
        win.setMark({ op: "snooze", until: ms / 1000, items: rows.map(win.brief) }, function () { if (win.body && mids.indexOf(win.body.mid) >= 0) { win.curKey = ""; win.body = null; win.readOpen = false; } });
        win.say(rows.length === 1 ? qsTr("Snoozed until %1").arg(win.whenWords(ms)) : qsTr("%1 messages snoozed until %2").arg(rows.length).arg(win.whenWords(ms)));
    }
    function unsnooze(rows) { win.setMark({ op: "unsnooze", mids: rows.map(function (m) { return m.mid; }) }); win.say(qsTr("Back in its folder")); }
    function remind(rows, ms) {
        rows = rows.filter(function (m) { return m.mid; });
        if (!rows.length) return;
        win.setMark({ op: "remind", until: ms / 1000, items: rows.map(win.brief) });
        win.say(qsTr("Mail will remind you %1").arg(win.whenWords(ms)));
    }
    function dropReminder(r) { win.setMark({ op: "unremind", ids: [r.id] }); win.say(qsTr("Reminder removed")); }
    function laterMenu(title, fn) {
        var rows = ML.laterChoices(Date.now()).map(function (c) { return { label: win.laterLabel(c.id) + "  ·  " + win.whenWords(c.when), icon: "clock", action: function () { fn(c.when); } }; });
        rows.push({ separator: true });
        rows.push({ label: qsTr("Pick a date and time…"), icon: "cal", action: function () { win.pickWhen(title, fn); } });
        return rows;
    }
    function snoozeMenu(rows) { return win.laterMenu(qsTr("Snooze until"), function (ms) { win.snooze(rows, ms); }); }
    function remindMenu(rows) { return win.laterMenu(qsTr("Remind me"), function (ms) { win.remind(rows, ms); }); }
    function toggleMute(rows) {
        rows = rows.filter(function (m) { return m.mid; });
        if (!rows.length) return;
        var on = !(win.marks.muted || {})[rows[0].thread || rows[0].mid];
        win.setMark({ op: on ? "mute" : "unmute", threads: rows.map(function (m) { return m.thread || m.mid; }) });
        win.say(on ? qsTr("Muted — new replies won't notify you") : qsTr("Conversation unmuted"));
        if (on && win.prefs.muteArchive) win.archive(rows);
    }
    function addPerson(kind, e) {
        e = String(e).trim().toLowerCase();
        if (!e.length) return;
        var l = win[kind].slice();
        if (l.indexOf(e) < 0) l.push(e);
        win.saveList(kind, l);
    }
    function dropPerson(kind, e) { win.saveList(kind, win[kind].filter(function (x) { return x !== e; })); }
    function toggleVip(e) {
        e = String(e || "").toLowerCase();
        if (!e.length) return;
        if (win.vipSet[e]) { win.dropPerson("vip", e); win.say(qsTr("%1 is no longer a VIP").arg(e)); }
        else { win.addPerson("vip", e); win.say(qsTr("%1 is a VIP").arg(e)); }
    }
    function blockSender(e, moveNow) {
        e = String(e || "").toLowerCase();
        if (!e.length) return;
        ask.show({ title: qsTr("Block %1?").arg(e), body: qsTr("New mail from this address goes straight to %1, with no notification. Unblock it in Preferences ▸ Blocked.").arg(win.prefs.blockAction === "trash" ? qsTr("Trash") : qsTr("Junk")),
                   choices: [{ id: "block", label: qsTr("Block") }], defaultId: "block" }, function (id) {
            if (id !== "block") return;
            win.addPerson("blocked", e);
            if (moveNow) {
                var rows = win.msgs.filter(function (m) { return m.from && String(m.from.email).toLowerCase() === e && m.folder.charAt(0) !== "@"; });
                if (rows.length) { if (win.prefs.blockAction === "trash") win.moveTo(rows, "trash"); else win.junk(rows); }
            }
            win.say(qsTr("%1 is blocked").arg(e));
        });
    }
    function moveTo(rows, use) { win.moveEach(rows, function (aid) { return win.useFolder(aid, use); }); }
    function ruleFrom(m) {
        win.openSheet("rules");
        win.sheetsPart().newRule({ name: qsTr("From %1").arg(win.who(m.from)), conds: [{ field: "from", op: "contains", value: m.from ? m.from.email : "" }], actions: [{ do: "archive" }] });
    }
    function runRulesNow() {
        win.accounts.forEach(function (a) {
            net.run(["runrules", a.id, "INBOX"], function (r) {
                if (!r.ok) { win.say(r.error); return; }
                win.say(qsTr("Rules sorted %1 messages").arg((r.ruled || []).length));
                if (win.acctId === a.id && win.folder === "INBOX") win.openFolder(a.id, "INBOX");
                win.loadFolders(a.id);
            });
        });
    }
    function saveEml(m, to) {
        if (!m) return;
        var nm = (String(m.subject || "message").replace(/[\/\\:*?"<>|]+/g, " ").trim().substring(0, 80) || "message") + ".eml";
        var done = function (p) {
            if (!p.ok) { if (p.error) win.say(p.error); return; }
            reading.run(["saveeml", m.acct, m.folder, String(m.uid), p.path], function (r) { win.lastSaved = r.ok ? String(r.path || p.path) : ""; win.say(r.ok ? qsTr("Saved “%1”").arg(String(r.path || p.path).split("/").pop()) : r.error); });
        };
        if (to) done({ ok: true, path: to });                 // the fence names the file; a person picks it below
        else dialog.run(["picksave", nm, qsTr("Save the message")], done);
    }

    // search: words and chips; Enter asks the server (or everything on this computer)
    function serverSearch() {
        var q = win.parsedQuery;
        if (!win.query.trim().length) return;
        if (q.everywhere || win.virtualFolder) {
            var lq = Object.assign({}, ML.serverQuery(q), { everything: !!q.everywhere });
            if (q.vip) lq.fromAny = win.vip;
            win.syncing = true;
            local.run(["localsearch", JSON.stringify(lq)], function (r) {
                win.syncing = false;
                if (!r.ok) { win.say(r.error); return; }
                win.serverResults = true;
                win.msgs = r.messages;
                win.say(qsTr("%1 found on this computer, in every account").arg(r.messages.length));
            });
            return;
        }
        if (!win.curAcct) return;
        win.syncing = true;
        var aid = win.acctId, name = win.folder;
        net.run(["search", aid, name, JSON.stringify(ML.serverQuery(q))], function (r) {
            win.syncing = false;
            if (!r.ok) { win.say(r.error); return; }
            win.serverResults = true;
            win.msgs = win.tag(q.vip ? r.messages.filter(function (m) { return m.from && win.vipSet[String(m.from.email).toLowerCase()]; }) : r.messages, aid, name);
            win.say(r.local ? qsTr("%1 found in the copy on this computer").arg(r.messages.length) : r.messages.length === 1 ? qsTr("1 message on the server matches") : qsTr("%1 messages on the server match").arg(r.messages.length));
        });
    }
    function clearSearch() { searchField.text = ""; win.query = ""; if (win.serverResults) { win.serverResults = false; win.openFolder(win.acctId, win.folder); } }
    function addToken(tok) {
        var t = searchField.text.trim();
        searchField.text = (t.length ? t + " " : "") + tok + (/:$/.test(tok) ? "" : " ");
        win.query = searchField.text;
        searchField.focusField();
        searchField.inputItem.cursorPosition = searchField.text.length;
    }
    function dropChip(c) {
        var esc = String(c.v).replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
        searchField.text = searchField.text.replace(new RegExp("\\b" + c.k + ":(\"" + esc + "\"|" + esc + ")\\s*", "i"), "").trim();
        win.query = searchField.text;
        if (win.serverResults) { win.serverResults = false; win.openFolder(win.acctId, win.folder); searchField.text = win.query; }
    }
    function searchMenu() {
        var d0 = new Date(), iso = function (days) { var d = new Date(d0.getFullYear(), d0.getMonth(), d0.getDate() - days); return Qt.formatDate(d, "yyyy-MM-dd"); };
        var rows = [
            { label: qsTr("From someone…"), icon: "user", hint: "from:", action: function () { win.addToken("from:"); } },
            { label: qsTr("To someone…"), icon: "user", hint: "to:", action: function () { win.addToken("to:"); } },
            { label: qsTr("Words in the subject…"), icon: "type", hint: "subject:", action: function () { win.addToken("subject:"); } },
            { label: qsTr("Has an attachment"), icon: "clip", hint: "has:attachment", action: function () { win.addToken("has:attachment"); } },
            { label: qsTr("Unread"), icon: "mail", hint: "is:unread", action: function () { win.addToken("is:unread"); } },
            { label: qsTr("Starred"), icon: "star", hint: "is:starred", action: function () { win.addToken("is:starred"); } },
            { label: qsTr("From a VIP"), icon: "heart", hint: "is:vip", action: function () { win.addToken("is:vip"); } },
            { label: qsTr("Last 7 days"), icon: "cal", hint: "after:", action: function () { win.addToken("after:" + iso(7)); } },
            { label: qsTr("Last 30 days"), icon: "cal", hint: "after:", action: function () { win.addToken("after:" + iso(30)); } },
            { label: qsTr("Older than a year"), icon: "cal", hint: "before:", action: function () { win.addToken("before:" + iso(365)); } },
            { label: qsTr("Bigger than 5 MB"), icon: "disk", hint: "larger:5M", action: function () { win.addToken("larger:5M"); } },
            { label: qsTr("Every account and folder"), icon: "layers", hint: "in:anywhere", action: function () { win.addToken("in:anywhere"); } }
        ];
        if (win.query.trim().length) {
            rows.push({ separator: true });
            rows.push({ label: qsTr("Save this search…"), icon: "plus", action: function () {
                win.askText({ title: qsTr("Save this search"), label: qsTr("Name in the folder list"), text: win.query.trim().substring(0, 40), accept: qsTr("Save") }, function (n) {
                    n = String(n || "").trim();
                    if (!n.length) return;
                    win.saveList("searches", win.searches.concat([{ name: n, query: win.query.trim() }]));
                    win.say(qsTr("“%1” is in the folder list").arg(n));
                });
            } });
        }
        return rows;
    }
    function openAttachment(a, save) {
        var b = win.letter();
        if (!b) return;
        if (save) {
            dialog.run(["picksave", a.name], function (p) {
                if (!p.ok) { if (p.error) win.say(p.error); return; }
                reading.run(["att", b.acct, b.folderName, String(b.uid), String(a.n), p.path], function (r) { win.say(r.ok ? qsTr("Saved “%1”").arg(r.name) : r.error); });
            });
            return;
        }
        var go = function () {
            reading.run(["att", b.acct, b.folderName, String(b.uid), String(a.n), "-"], function (r) {
                if (!r.ok) { win.say(r.error); return; }
                Quickshell.execDetached(["xdg-open", r.path]);
                win.say(qsTr("Opening “%1”").arg(r.name));
            });
        };
        if (!a.risky) { go(); return; }
        ask.show({ title: qsTr("“%1” can run programs").arg(a.name), body: qsTr("Files like this one can change your computer when opened. Only open it if you were expecting it from %1.").arg(win.who(b.from)),
                   warn: qsTr("Mail never opens these by itself."), choices: [{ id: "save", label: qsTr("Save it instead") }, { id: "open", label: qsTr("Open anyway") }], defaultId: "save" }, function (id) {
            if (id === "open") go(); else if (id === "save") win.openAttachment(a, true);
        });
    }
    function stageAttachment(a) {
        var b = win.letter(), k = b ? b.acct + ":" + b.folderName + ":" + b.uid + ":" + a.n : "";
        if (!b || win.attPaths[k] || a.size > 40 * 1048576) return;
        reading.run(["att", b.acct, b.folderName, String(b.uid), String(a.n), "@drag"], function (r) { if (r.ok) { var o = Object.assign({}, win.attPaths); o[k] = r.path; win.attPaths = o; } });
    }
    function attPath(a) { var b = win.body; return b ? (win.attPaths[b.acct + ":" + b.folderName + ":" + b.uid + ":" + a.n] || "") : ""; }
    function saveAllAttachments() {
        var b = win.letter();
        if (!b || !b.attachments.length) return;
        dialog.run(["picksave", b.attachments[0].name], function (p) {
            if (!p.ok) return;
            var dir = p.path.substring(0, p.path.lastIndexOf("/"));
            b.attachments.forEach(function (a) { reading.run(["att", b.acct, b.folderName, String(b.uid), String(a.n), dir], function () { }); });
            win.say(qsTr("Saved %1 attachments to %2").arg(b.attachments.length).arg(dir));
        });
    }
    function printMsg() {
        var b = win.letter();
        if (!b) return;
        var head = qsTr("From: %1").arg(win.addrList([b.from])) + "\n" + qsTr("To: %1").arg(win.addrList(b.to)) + (b.cc.length ? "\n" + qsTr("Cc: %1").arg(win.addrList(b.cc)) : "")
                 + "\n" + qsTr("Date: %1").arg(win.fmtStamp(b.date, ("ddd d MMM yyyy, " + Prefs.timeFmt))) + "\n" + qsTr("Subject: %1").arg(b.subject) + "\n\n";
        win.printer().open({ kind: "text", title: b.subject || qsTr("Message"), text: head + (b.text || ""), markdown: false });
    }
    function openLink(l) {
        if (/^mailto:/i.test(l)) { win.compose(ML.mailto(l)); return; }
        if (!/^https?:/i.test(l)) return;
        var shown = win.body && win.body.deceptive ? win.body.deceptive[l] : "";
        if (shown) {
            ask.show({ title: qsTr("This link isn't what it says"), body: qsTr("The text says “%1”, but the link goes to %2.").arg(shown).arg(win.hostOf(l)),
                       detail: l, warn: qsTr("Links like this are how fake log-in pages steal passwords."),
                       choices: [{ id: "copy", label: qsTr("Copy the real address") }, { id: "open", label: qsTr("Open anyway") }], defaultId: "copy" }, function (id) {
                if (id === "open") Quickshell.execDetached(["xdg-open", l]);
                else if (id === "copy") { win.copyText(l); win.say(qsTr("Address copied")); }
            });
            return;
        }
        Quickshell.execDetached(["xdg-open", l]);
    }
    function showUnsub() {
        var b = win.letter();
        if (!b || !b.unsub || !b.unsub.how) return;
        win.sheetsPart().showUnsub(Object.assign({}, b.unsub, { listName: b.listName, from: b.from, acct: b.acct, folder: b.folderName, uid: b.uid }));
        win.openSheet("unsub");
    }

    // ══ COMPOSE ═════════════════════════════════════════════════════════════════════════════════
    function identityFor(aid, toList) { return ML.identityFor(ML.identities(win.accounts), aid, toList); }
    function sigFor(id) { return id && id.signature ? id.signature : ""; }
    // then(): the new letter is in the writer. One that is being written is kept in Drafts first, and stays when that fails.
    function compose(seed, then) {
        if (win.acctsLost) { Bus.mailOpen = true; win.closeSheet(); return; }         // the page says what is wrong and what to do
        if (!win.accounts.length) { win.openSheet("setup"); win.say(qsTr("Set up an account first.")); return; }
        Bus.mailOpen = true;
        if (win.composeOn && !win.composer.isEmpty()) {
            win.composer.keep(function (r) {
                if (!r.ok) { win.say(qsTr("The message you are writing could not be saved, so it stays open.")); return; }
                win.composeOn = false;
                win.compose(seed, then);
            });
            return;
        }
        var aid = (seed && seed.account) || (win.curAcct ? win.acctId : win.accounts[0].id);
        var id = (seed && seed.fromEmail) ? null : win.identityFor(aid, seed && seed.toMe ? seed.toMe : []);
        var rich = win.prefs.compose !== "plain";
        var sig = win.sigFor(id);
        var d = Object.assign({ id: "", account: aid, fromEmail: id ? id.email : "", to: "", cc: "", bcc: "", subject: "", attachments: [], inReplyTo: "", references: "", replyTo: 0, replyFolder: "" }, seed || {});
        if (!seed || (seed.text === undefined && seed.html === undefined)) {
            var own = String(seed && seed.body ? seed.body : "");
            d.text = own + (sig ? "\n\n-- \n" + sig : "");
            d.html = rich ? ML.textToHtml(own) + (sig ? "<br><br>-- <br>" + ML.textToHtml(sig) : "") : "";
        }
        d.rich = d.rich !== undefined ? d.rich : rich;
        // its name in Drafts from the first moment: two saves on their way never make two drafts, of which one stays behind when it is sent
        if (!d.id) { d.id = "d" + Date.now().toString(36) + Math.floor(Math.random() * 1e6).toString(36); d.fresh = true; }
        local.run(["contacts"], function (r) { if (r.ok) win.contacts = r.contacts; });
        win.composeOn = true;
        win.composer.load(d);
        if (d.unsure) win.composer.setError(qsTr("It is not known whether this message went out."));
        if (then) then();
    }
    // A letter that did not go comes back into the writer; with another one in there it waits until that is closed.
    function giveBack(d, why) {
        if (win.composeOn && !win.composer.isEmpty()) {
            win.givenBack = win.givenBack.concat([{ d: d, why: why }]);
            win.say(why + " " + qsTr("It opens again when you close the message you are writing."));
            return;
        }
        win.compose(d, function () { win.composer.setError(why); });
        win.say(why);
    }
    onComposeOnChanged: if (!win.composeOn && win.givenBack.length) Qt.callLater(function () {
        if (win.composeOn || !win.givenBack.length) return;
        var g = win.givenBack[0];
        win.givenBack = win.givenBack.slice(1);
        win.giveBack(g.d, g.why);
    })
    function quoteHead(b) { return b.date > 0 ? qsTr("On %1, %2 wrote:").arg(win.fmtStamp(b.date, ("d MMM yyyy, " + Prefs.timeFmt))).arg(win.who(b.from)) : qsTr("%1 wrote:").arg(win.who(b.from)); }
    function replySeed(b, all, extra) {
        var a = win.acctById(b.acct), mine = {};
        ML.identities(win.accounts).forEach(function (i) { mine[i.email.toLowerCase()] = true; });
        var to = win.addrList(b.replyTo && b.replyTo.length ? b.replyTo : [b.from]);
        var cc = "";
        if (all) cc = win.addrList((b.to || []).concat(b.cc || []).filter(function (x) { var e = x.email.toLowerCase(); return !mine[e] && e !== (b.from.email || "").toLowerCase(); }));
        var id = win.identityFor(b.acct, (b.to || []).concat(b.cc || []));
        var sig = win.sigFor(id), above = a && a.sigAbove, rich = win.prefs.compose !== "plain";
        var own = String(extra || "");
        var qText = "\n\n" + win.quoteHead(b) + "\n" + String(b.text || "").split("\n").map(function (l) { return "> " + l; }).join("\n");
        var sigT = sig ? "\n\n-- \n" + sig : "";
        var text = own + (above ? sigT + qText : qText + sigT);
        var qHtml = "<br><br>" + ML.esc(win.quoteHead(b)) + "<blockquote style=\"margin:0 0 0 6px;padding-left:10px;border-left:2px solid #888\">" + ML.textToHtml(b.text || "") + "</blockquote>";
        var sigH = sig ? "<br><br>-- <br>" + ML.textToHtml(sig) : "";
        var html = ML.textToHtml(own) + (above ? sigH + qHtml : qHtml + sigH);
        return { account: b.acct === "@file" ? win.acctId : b.acct, fromEmail: id ? id.email : "", to: to, cc: cc, subject: /^re:/i.test(b.subject) ? b.subject : "Re: " + b.subject,
                 text: text, html: rich ? html : "", rich: rich, inReplyTo: b.mid, references: (b.references ? b.references + " " : "") + b.mid,
                 replyTo: b.acct === "@file" ? 0 : b.uid, replyFolder: b.acct === "@file" ? "" : b.folderName, caretTop: true };
    }
    function reply(all, extra) { win.withLetter(function () { win.compose(win.replySeed(win.body, all, extra)); }); }
    function forward() { win.withLetter(win.forwardNow); }
    function forwardNow() {
        var b = win.body;
        var a = win.acctById(b.acct), id = win.identityFor(b.acct, b.to || []), sig = win.sigFor(id), rich = win.prefs.compose !== "plain";
        var headT = qsTr("---------- Forwarded message ----------") + "\n" + qsTr("From: %1").arg(win.addrList([b.from])) + "\n" + qsTr("Date: %1").arg(win.fmtStamp(b.date, ("d MMM yyyy, " + Prefs.timeFmt))) + "\n" + qsTr("Subject: %1").arg(b.subject) + "\n" + qsTr("To: %1").arg(win.addrList(b.to));
        var text = (sig ? "\n\n-- \n" + sig : "") + "\n\n" + headT + "\n\n" + (b.text || "");
        var html = (sig ? "<br><br>-- <br>" + ML.textToHtml(sig) : "") + "<br><br>" + ML.textToHtml(headT) + "<br><br>" + (b.hasHtml ? String(b.html).replace(/@@QUOTE@@/g, Paper.sentQuote) : ML.textToHtml(b.text || ""));
        var fwd = /^fwd?:/i.test(b.subject) ? b.subject : "Fwd: " + b.subject;
        win.compose({ account: b.acct === "@file" ? win.acctId : b.acct, fromEmail: id ? id.email : "", subject: fwd, text: text, html: rich ? html : "", rich: rich, caretTop: true }, function () {
            var no = win.composer.loads;                 // its files go to this letter, not to one that is opened meanwhile
            b.attachments.forEach(function (at) {
                reading.run(["att", b.acct, b.folderName, String(b.uid), String(at.n), "-"], function (r) {
                    if (win.composer.loads !== no) return;
                    if (r.ok) win.composer.addFiles([r.path], true); else win.composer.setError(qsTr("“%1” is not attached: %2").arg(at.name).arg(r.error));
                });
            });
        });
    }
    function quickReply(t) { win.reply(false, t); }
    function editDraft(id) { for (var i = 0; i < win.drafts.length; i++) if (win.drafts[i].id === id) { win.compose(win.drafts[i]); return; } }
    function pickAttachments() { dialog.run(["pickatt"], function (r) { if (r.ok) win.composer.addFiles(r.paths || [r.path]); else if (r.error) win.say(r.error); }); }
    function pickPictures() { dialog.run(["pickimg"], function (r) { if (r.ok) win.composer.insertPictures(r.paths || [r.path]); else if (r.error) win.say(r.error); }); }
    function closeCompose(keep) {
        if (!win.composer) { win.takeKeys(); return; }       // it has not been there yet: nothing to close
        var shut = function () { win.composer.stopTimers(); win.composeOn = false; win.takeKeys(); };
        if (!keep || win.composer.isEmpty()) { shut(); return; }
        win.composer.keep(function (r) {                 // it closes when the letter is on the disk, and not before
            if (!r.ok) { win.say(qsTr("Not saved, so the message stays open.")); return; }
            win.say(qsTr("Saved in Drafts"));
            shut();
        });
    }
    function discardCompose() {
        if (!win.composer) { win.takeKeys(); return; }       // it has not been there yet: nothing to close
        var done = function () { win.composer.stopTimers(); if (win.composer.draft.id) local.run(["dropdraft", win.composer.draft.id], function () { win.loadDrafts(); }); win.composeOn = false; win.takeKeys(); };
        if (win.composer.isEmpty()) { done(); return; }
        ask.show({ title: qsTr("Discard this message?"), body: qsTr("What you wrote will be gone. Close it instead to keep it in Drafts."),
                   choices: [{ id: "keep", label: qsTr("Keep in Drafts") }, { id: "drop", label: qsTr("Discard") }], defaultId: "keep" }, function (id) {
            if (id === "drop") done();
            else if (id === "keep") win.closeCompose(true);
        });
    }
    // the checks before anything leaves, in the order a person would want them
    function trySend(d, at) {
        if (!ML.addresses(d.to).length && !ML.addresses(d.cc).length && !ML.addresses(d.bcc).length) { win.composer.setError(qsTr("Add someone to send it to.")); win.composer.focusTo(); return; }
        var bad = ML.badAddress(d.to + "," + d.cc + "," + d.bcc);
        if (bad.length) { win.composer.setError(qsTr("“%1” isn't an email address — check who to send it to.").arg(bad)); return; }
        var steps = [];
        if (!d.subject.trim().length) steps.push(function (next) {
            ask.show({ title: qsTr("Send without a subject?"), body: qsTr("People see an empty subject line in their list."), choices: [{ id: "add", label: qsTr("Add a subject") }, { id: "send", label: qsTr("Send anyway") }], defaultId: "add" }, function (id) { if (id === "send") next(); });
        });
        var word = win.prefs.attachWarn && !d.attachments.length && !(d.inline || []).length ? ML.forgotAttachment(d.text) : "";
        if (word) steps.push(function (next) {
            ask.show({ title: qsTr("Did you mean to attach a file?"), body: qsTr("The message says “%1”, but nothing is attached.").arg(word), choices: [{ id: "att", label: qsTr("Attach files") }, { id: "send", label: qsTr("Send anyway") }], defaultId: "att" }, function (id) {
                if (id === "send") next(); else if (id === "att") win.pickAttachments();
            });
        });
        if (win.prefs.attachWarn && win.composer.tooBig) steps.push(function (next) {
            ask.show({ title: qsTr("These files are probably too big"), body: qsTr("They add up to %1; %2 takes about %3 MB in one message, so it may come back undelivered. A share link from a cloud drive works for big files.").arg(ML.size(win.composer.totalBytes)).arg(win.providerName(d.account)).arg(win.maxMB(d.account)),
                       choices: [{ id: "back", label: qsTr("Go back") }, { id: "send", label: qsTr("Try anyway") }], defaultId: "back" }, function (id) { if (id === "send") next(); });
        });
        if (d.unsure) steps.push(function (next) { win.askAgain(next); });
        var i = 0;
        var next = function () { if (i < steps.length) steps[i++](next); else win.sendGo(d, at); };
        next();
    }
    function sendGo(d, at) {
        d.draft = d.id || "";
        if (win.pendingSend) { undoT.stop(); win.reallySend(); }       // the one before this goes now: its time to undo is over
        win.composer.stopTimers();
        win.composeOn = false;
        win.takeKeys();
        if (at) {
            win.write(local, ["queue", d.account], Object.assign({}, d, { sendAt: at / 1000, id: "" }), function (r) {
                win.loadOutbox(); win.loadDrafts();
                if (!r.ok) { win.giveBack(r.silent ? Object.assign({}, d, { unsure: true }) : d, r.silent ? qsTr("It is not known whether this message was scheduled. Look in Scheduled.") : qsTr("Not scheduled: %1").arg(r.error)); return; }
                win.say(qsTr("Scheduled for %1. It goes out while the shell is running (Mail can be closed).").arg(win.whenWords(at)));
            });
            return;
        }
        var kept = false, after = null;
        win.pendingSend = d;
        win.pendingKept = function (then) { if (kept) then(); else after = then; };
        win.write(local, ["savedraft"], d, function (r) {
            if (r.ok) d.id = d.draft = r.id;
            kept = true;
            if (after) after();
        });
        if (!win.prefs.undoSeconds) { win.reallySend(); return; }
        win.undoLeft = win.prefs.undoSeconds;
        undoT.restart();
    }
    // A letter for the helper. One argument holds 128 KB at most, and a long letter is longer: then it goes in on stdin.
    function write(lane, args, d, cb) {
        var t = JSON.stringify(d), long = t.length > 30000;
        lane.run(args.concat([long ? "-" : t]), cb, long ? t : undefined);
    }
    Timer { id: undoT; interval: 1000; repeat: true; onTriggered: { win.undoLeft--; if (win.undoLeft <= 0) { undoT.stop(); win.reallySend(); } } }
    function reallySend() {
        var d = win.pendingSend, kept = win.pendingKept;
        win.pendingSend = null;
        win.undoLeft = 0;
        if (d) kept(function () { win.sendNow(d); });
    }
    function sendNow(d) {
        win.write(net, ["send", d.account], d, function (r) {
            if (r.ok) {
                var not = r.refused || [];
                win.say(not.length ? qsTr("Sent, but not to %1: the server did not take that address.").arg(not.join(", ")) : r.savedIn ? qsTr("Sent. A copy is in %1.").arg(r.savedIn) : qsTr("Sent."));
                if (d.replyTo && d.replyFolder) win.msgs = win.msgs.map(function (m) { return m.uid === d.replyTo && m.folder === d.replyFolder && m.acct === d.account ? Object.assign({}, m, { answered: true }) : m; });
                win.loadDrafts();
                if (d.followUp) win.loadMarks();
                if (win.folderUse === "sent") win.sync();
                return;
            }
            win.loadDrafts();
            if (r.kind === "unsure" || r.silent) {       // never again by itself: the person looks, and decides
                win.giveBack(Object.assign({}, d, { unsure: true }), qsTr("It is not known whether this message went out."));
            } else if (r.kind === "offline" || r.kind === "server") {
                // no connection: it waits in Scheduled and goes as soon as it can
                win.write(local, ["queue", d.account], Object.assign({}, d, { sendAt: (Date.now() + 60000) / 1000, id: "", error: r.error }), function (q) {
                    win.loadOutbox(); win.loadDrafts();
                    if (q.ok) win.say(qsTr("Not sent yet: %1 It waits in Scheduled and goes by itself.").arg(r.error));
                    else win.giveBack(q.silent ? Object.assign({}, d, { unsure: true }) : d, qsTr("Not sent, and not kept in Scheduled: %1").arg(q.error));
                });
            } else win.giveBack(d, qsTr("Not sent: %1").arg(r.error));
        });
    }
    function undoSend() {
        undoT.stop();
        var d = win.pendingSend;
        win.pendingSend = null;
        win.undoLeft = 0;
        if (d) win.giveBack(d, qsTr("Not sent. You can keep writing."));
    }
    // yes() when the person wants a letter sent again that may have gone out already
    function askAgain(yes) {
        ask.show({ title: qsTr("Send this message again?"), body: qsTr("It may have gone out already: the connection ended before the server confirmed it. Look in Sent, or ask the person, so that it does not arrive twice."),
                   choices: [{ id: "back", label: qsTr("Go back") }, { id: "send", label: qsTr("Send it again") }], defaultId: "back" }, function (id) { if (id === "send") yes(); });
    }
    // a scheduled letter gets another time. One that may have gone out already only after a question.
    function requeue(s, ms, done, again) {
        if (s.unsure && !again) { win.askAgain(function () { win.requeue(s, ms, done, true); }); return; }
        win.write(local, ["queue", s.account], Object.assign({}, s, { sendAt: ms / 1000 }, again ? { again: true } : {}), function (r) {
            win.loadOutbox();
            if (r.ok) done();
            else if (r.kind === "unsure" && !again) win.askAgain(function () { win.requeue(s, ms, done, true); });
            else win.say(r.error);
        });
    }
    function sendScheduledNow(s) { win.requeue(s, Date.now() - 1000, function () { win.sendQueue(); }); }
    function unschedule(s, edit) {
        local.run(["unqueue", s.id], function (r) {
            win.loadOutbox(); win.loadDrafts();
            if (!r.ok) { win.say(r.error); return; }
            if (!r.message) return;
            var d = r.message;                       // it is in Drafts already: the helper moved it there
            if (edit) win.compose(d);
            else if (!r.draft) win.giveBack(d, qsTr("Taken back, but not saved yet."));
            else win.say(d.unsure ? qsTr("It's back in Drafts. It is not known whether it went out before.") : qsTr("It's back in Drafts"));
        });
    }
    function reschedule(s) { win.pickWhen(qsTr("Send it on"), function (ms) { win.requeue(s, ms, function () { win.say(qsTr("Goes %1").arg(win.whenWords(ms))); }); }); }

    // ══ SHEETS ══════════════════════════════════════════════════════════════════════════════════
    function openSheet(k) {
        if (k === "setup" && win.acctsClosed) { win.checkStores(); return; }          // nothing could be saved; the page or the bar says why
        if (k === "setup") { win.setupPart().mode = "setup"; win.setupPart().reset(); }
        if (k === "rules") win.sheetsPart().loadRules();
        if (k === "templates") win.sheetsPart().loadTemplates();
        if (k === "prefs") mimeQ.running = true;
        win.sheetsPart().kind = k;
        win.sheet = k;
        win.sheetTop();
    }
    function closeSheet() { win.sheet = ""; if (win.sheetPart) win.sheetPart.kind = ""; win.takeKeys(); }
    function askText(spec, cb) { win.openSheet("prompt"); win.sheetsPart().prompt(spec, cb); }
    function pickWhen(title, cb) { win.openSheet("when"); win.sheetsPart().pickWhen(title, cb); }
    function menuAt(item, title, rows) { var g = item.mapToItem(null, 0, item.height); Menu.openAtPointer(rows, null, title || "", win.x + g.x, win.y + g.y); }

    // ══ ALWAYS ON: push, the timer, reminders, scheduled mail, notifications, the badge ═══════════
    property string idleKey: ""
    readonly property bool pushOn: win.alive && win.prefs.push && win.accounts.length > 0
    function setConn(aid, state, err, retry) { var c = Object.assign({}, win.conn); c[aid] = { state: state, error: err || "", retry: retry || 0 }; win.conn = c; }
    function idleEvent(line) {
        var e;
        try { e = JSON.parse(line); } catch (x) { return; }
        win.heed(e);
        if (e.event === "online") { win.setConn(e.acct, "online", "", 0); win.syncInbox(e.acct, false); }
        else if (e.event === "changed") win.syncInbox(e.acct, false);
        else if (e.event === "offline") win.setConn(e.acct, "offline", e.error, e.retry);
    }
    Repeater {
        model: win.pushOn && win.idleKey.length ? win.idleKey.split(",") : []
        delegate: Item {
            id: idler
            required property string modelData
            Process {
                running: true
                command: ["python3", win.io, "idle", idler.modelData]
                stdout: SplitParser { onRead: function (line) { win.idleEvent(line); } }
            }
            Component.onCompleted: win.setConn(idler.modelData, "connecting", "", 0)
        }
    }
    Timer {
        id: checkT
        interval: Math.max(1, win.prefs.checkEvery) * 60000
        running: win.alive && win.booted && win.prefs.checkEvery > 0 && win.accounts.length > 0
        repeat: true
        onTriggered: net.run(["check"], function (r) {
            if (!r.ok) return;
            Object.keys(r.byAccount || {}).forEach(function (aid) { win.setUnread(aid, r.byAccount[aid]); win.setConn(aid, "online", "", 0); });
            (r.errors || []).forEach(function (x) { win.setConn(x.account, "offline", x.error, 0); });
            win.notifyNew(r.new || []);
            if (Bus.mailOpen && !win.serverResults && (r.new || []).length) { if (win.folder === "@all") win.loadAll(false); else if (win.folder === "INBOX") local.run(["list", win.acctId, "INBOX"], function (l) { if (l.ok && win.folder === "INBOX" && !win.serverResults) win.msgs = win.tag(l.messages, win.acctId, "INBOX"); }); }
        })
    }
    Timer {
        id: dueT
        interval: 60000
        repeat: true
        triggeredOnStart: true
        running: win.alive && win.booted && ((win.marks.snooze || []).length > 0 || (win.marks.remind || []).length > 0)
        onTriggered: local.run(["due"], function (r) {
            if (!r.ok) return;
            win.marks = Object.assign({}, win.marks, { snooze: r.snooze, remind: r.remind });
            (r.woke || []).forEach(function (s) {
                if (s.acct && s.uid) net.run(["flag", s.acct, s.folder, String(s.uid), "-", "seen"], function () { if (Bus.mailOpen && win.acctId === s.acct && win.folder === s.folder) win.sync(); });
                win.toast(qsTr("Back from snooze"), win.who(s.from) + " — " + (s.subject || qsTr("(no subject)")), s, false);
            });
            (r.due || []).forEach(function (d) {
                if (d.kind === "noreply") win.toast(qsTr("No reply yet"), qsTr("Nobody has answered “%1”").arg(d.subject || qsTr("(no subject)")), d, true);
                else win.toast(qsTr("Reminder"), win.who(d.from) + " — " + (d.subject || qsTr("(no subject)")), d, true);
            });
        })
    }
    Timer {
        id: sendqT
        interval: 30000
        repeat: true
        triggeredOnStart: true
        running: win.alive && win.booted && win.outbox.length > 0
        onTriggered: { var due = win.outbox.some(function (o) { return !o.unsure && o.sendAt * 1000 <= Date.now() + 1000; }); if (due) win.sendQueue(); }
    }
    function sendQueue() {
        net.run(["sendqueue"], function (r) {
            win.loadOutbox();
            if (!r.ok) { if (r.kind === "disk") win.say(r.error); return; }
            // an address the server refused is told with a card that stays, whether Mail is open or not, and no other letter's
            // good news takes its place (T-0269)
            var name = function (s) { return s.subject || qsTr("(no subject)"); }, sent = r.sent || [];
            var refused = sent.filter(function (s) { return (s.refused || []).length > 0; }), clean = sent.filter(function (s) { return !(s.refused || []).length; });
            refused.forEach(function (s) {
                Bus.announceWith(qsTr("Scheduled mail didn't reach everybody"), qsTr("“%2” was sent, but not to %1: the server did not take that address.").arg(s.refused.join(", ")).arg(name(s)), "Mail", "notification", [], true, false);
            });
            if (refused.length) win.say(refused.length === 1 ? qsTr("Sent, but not to %1: the server did not take that address.").arg(refused[0].refused.join(", "))
                                        : qsTr("%1 messages were sent, but not to every address: %2").arg(refused.length).arg(refused.map(function (s) { return s.refused.join(", "); }).join(", ")));
            else if (clean.length) win.say(clean.length === 1 ? qsTr("Sent “%1” as scheduled").arg(name(clean[0])) : qsTr("%1 messages sent as scheduled").arg(clean.length));
            if (clean.length && !Bus.mailOpen) Bus.announceWith(qsTr("Scheduled mail sent"), clean.map(name).join(", "), "Mail", "notification", [], false, false);
            (r.failed || []).forEach(function (f) { if (f.kind === "disk") win.say(f.error); if (f.kind === "auth" || f.kind === "size" || f.kind === "quota") Bus.announceWith(qsTr("Scheduled mail didn't go"), (f.subject || qsTr("(no subject)")) + " — " + f.error, "Mail", "notification", [], true, false); });
        });
    }
    // one card for one message, with buttons that act on it
    function toast(title, line, m, sticky) {
        var acts = [];
        if (m.acct && m.uid) acts.push({ text: qsTr("Open"), invoke: function () { win.reveal(m.acct, m.folder || "INBOX", m.uid, ""); } });
        if (m.id && m.kind) acts.push({ text: qsTr("Done"), invoke: function () { win.dropReminder(m); } });
        Bus.announceWith(title, line, "Mail", "notification", acts, !!sticky, false);
    }
    function notifyNew(rows) {
        if (!win.prefsLoaded || win.prefsError.length > 0 || win.listBad("prefs").length > 0 || !win.prefs.notify || !rows.length) return;
        rows = rows.filter(function (x) {
            var a = win.acctById(x.account);
            if (a && a.notify === false) return false;
            if (win.prefs.notifyVip && !(x.from && win.vipSet[String(x.from.email).toLowerCase()])) return false;
            return true;
        });
        if (!rows.length) return;
        if (rows.length === 1) {
            var n = rows[0], vipTag = n.from && win.vipSet[String(n.from.email).toLowerCase()] ? "♥ " : "";
            var acts = [
                { text: qsTr("Reply"), invoke: function () { win.reveal(n.account, n.folder || "INBOX", n.uid, "reply"); } },
                { text: qsTr("Archive"), invoke: function () { win.quickMove(n, "archive"); } },
                { text: qsTr("Mark read"), invoke: function () { net.run(["flag", n.account, n.folder || "INBOX", String(n.uid), "+", "seen"], function () { win.setUnread(n.account, Math.max(0, (win.inboxUnread[n.account] || 1) - 1)); }); } }
            ];
            Bus.announceWith(vipTag + (win.who(n.from) || qsTr("New mail")), (n.subject || qsTr("(no subject)")) + (n.snippet ? "\n" + String(n.snippet).substring(0, 140) : ""), "Mail", "notification", acts, false, false);
        } else {
            var names = [], seen = {};
            rows.forEach(function (x) { var w = win.who(x.from); if (!seen[w]) { seen[w] = true; names.push(w); } });
            Bus.announceWith(qsTr("%1 new messages").arg(rows.length), names.slice(0, 4).join(", ") + (names.length > 4 ? qsTr(" and others") : ""), "Mail", "notification",
                             [{ text: qsTr("Open Mail"), invoke: function () { win.reveal(rows[0].account, "INBOX", 0, ""); } }], false, false);
        }
    }
    function reveal(aid, folder, uid, then) {
        Bus.mailOpen = true;
        win.firstOpen();
        win.boot(function () {
            win.pendingOpen = uid ? { acct: aid, folder: folder, uid: uid, then: then } : null;
            win.openFolder(aid, folder);
        });
    }
    function quickMove(n, use) {
        var go = function () {
            var d = use === "archive" ? win.archiveOf(n.account) : win.useFolder(n.account, use);
            if (!d) { Bus.announceWith(qsTr("No Archive folder"), win.acctName(win.acctById(n.account)), "Mail", "notification", [], false, false); return; }
            net.run(["move", n.account, n.folder || "INBOX", String(n.uid), d], function (r) {
                if (!r.ok) return;
                if (Bus.mailOpen && (win.folder === "INBOX" || win.folder === "@all")) win.msgs = win.msgs.filter(function (m) { return !(m.acct === n.account && m.uid === n.uid && m.folder === (n.folder || "INBOX")); });
                win.syncInbox(n.account, false);
            });
        };
        if (win.folders[n.account]) go();
        else local.run(["cachedfolders", n.account], function (f) { if (f.ok) win.setFolders(n.account, f.folders); go(); });
    }

    // ══ KEYS ════════════════════════════════════════════════════════════════════════════════════
    function onKey(k, mods, txt) {
        var ctrl = (mods & Qt.ControlModifier) !== 0, shift = (mods & Qt.ShiftModifier) !== 0;
        if (win.composeOn || win.sheet !== "") return false;
        if (ctrl && k === Qt.Key_N) { win.compose(null); return true; }
        if (ctrl && shift && k === Qt.Key_R) { win.reply(true); return true; }
        if (ctrl && k === Qt.Key_R) { win.reply(false); return true; }
        if (ctrl && shift && k === Qt.Key_F) { win.forward(); return true; }
        if (ctrl && k === Qt.Key_F) { searchField.focusField(); searchField.inputItem.selectAll(); return true; }
        if (ctrl && k === Qt.Key_U) { win.toggleRead(); return true; }
        if (ctrl && k === Qt.Key_P) { win.printMsg(); return true; }
        if (ctrl && k === Qt.Key_S) { win.saveEml(win.curMsg); return true; }
        if (ctrl && k === Qt.Key_O) { win.openEml(); return true; }
        if (ctrl && k === Qt.Key_0) { if (win.accounts.length > 1) win.openFolder(win.acctId, "@all"); return true; }
        if (ctrl && k >= Qt.Key_1 && k <= Qt.Key_9) { var ai = k - Qt.Key_1; if (ai < win.accounts.length) win.openFolder(win.accounts[ai].id, "INBOX"); return true; }
        if (ctrl && k === Qt.Key_A && !searchField.editing) { var s = {}; win.shown.forEach(function (m) { s[win.keyOf(m)] = true; }); win.sel = s; return true; }
        if (ctrl && !shift && k === Qt.Key_Z && !searchField.editing) { if (win.undoLeft > 0) { win.undoSend(); return true; } return win.undoMove(); }
        if (k === Qt.Key_F5) { win.checkAll(); return true; }
        if (k === Qt.Key_Delete) { win.trash(); return true; }
        if (searchField.editing) return false;
        var t = win.targets;
        if (k === Qt.Key_Down || k === Qt.Key_J) { win.selectAt(Math.min(win.shown.length - 1, win.curIndex() + 1), shift ? Qt.ShiftModifier : 0); return true; }
        if (k === Qt.Key_Up || k === Qt.Key_K) { win.selectAt(Math.max(0, win.curIndex() - 1), shift ? Qt.ShiftModifier : 0); return true; }
        if (k === Qt.Key_Home) { win.selectAt(0, 0); return true; }
        if (k === Qt.Key_End) { win.selectAt(win.shown.length - 1, 0); return true; }
        if (k === Qt.Key_Return || k === Qt.Key_Enter) { if (win.curMsg) { win.readOpen = true; if (!win.body) win.openMsg(win.curMsg); } return true; }
        if (txt === "?") { win.openSheet("keys"); return true; }
        if (txt === "#") { win.trash(); return true; }
        if (txt === "!") { win.junk(); return true; }
        if (txt === "/") { searchField.focusField(); return true; }
        if (ctrl) return false;
        if (k === Qt.Key_S) { win.toggleStar(); return true; }
        if (k === Qt.Key_U) { win.toggleRead(); return true; }
        if (k === Qt.Key_E) { win.archive(); return true; }
        if (k === Qt.Key_R) { win.reply(shift); return true; }
        if (k === Qt.Key_F) { win.forward(); return true; }
        if (k === Qt.Key_M) { win.toggleMute(t); return true; }
        if (k === Qt.Key_V && t.length) { win.menuAt(listBox, qsTr("Move to"), win.moveMenuRows(t)); return true; }
        if (k === Qt.Key_L && t.length) { win.menuAt(listBox, qsTr("Flag"), win.flagMenu(t)); return true; }
        if (k === Qt.Key_B && t.length) { win.menuAt(listBox, qsTr("Snooze until"), win.snoozeMenu(t)); return true; }
        if (k === Qt.Key_H && t.length) { win.menuAt(listBox, qsTr("Remind me"), win.remindMenu(t)); return true; }
        if (k === Qt.Key_Escape) {
            if (win.fileOpen) { win.closeFile(); return true; }
            if (win.readOpen && win.prefs.pane === "off") { win.readOpen = false; return true; }
            if (Object.keys(win.sel).length) { win.sel = ({}); return true; }
            if (win.query.length) { win.clearSearch(); return true; }
            return false;
        }
        return false;
    }
    function curIndex() { return win.curRow; }
    function takeKeys() { keyHost.forceActiveFocus(); }

    function msgMenu(m) {
        var rows = win.selRows.length > 1 && win.sel[win.keyOf(m)] ? win.selRows : [m];
        var one = rows.length === 1, real = m.folder.charAt(0) !== "@" || !!m.snz || !!(m.rem && m.rem.uid);
        var e = m.from ? String(m.from.email || "").toLowerCase() : "";
        if (m.folder === "@scheduled") return [
            { label: qsTr("Send now"), icon: "next", action: function () { win.sendScheduledNow(m.sched); } },
            { label: qsTr("Change the time…"), icon: "clock", action: function () { win.reschedule(m.sched); } },
            { label: qsTr("Edit"), icon: "pen", action: function () { win.unschedule(m.sched, true); } },
            { separator: true },
            { label: qsTr("Don't send it (back to Drafts)"), icon: "x", danger: true, action: function () { win.unschedule(m.sched, false); } }
        ];
        if (m.folder === "@drafts") return [
            { label: qsTr("Keep writing"), icon: "pen", action: function () { win.editDraft(m.draftId); } },
            { label: qsTr("Delete draft"), icon: "trash", danger: true, action: function () { win.trash([m]); } }
        ];
        var out = [
            { label: qsTr("Reply"), icon: "undo", hint: "R", enabled: one && real, action: function () { win.sel = ({}); win.openMsg(m); win.reply(false); } },
            { label: qsTr("Forward"), icon: "redo", hint: "F", enabled: one && real, action: function () { win.sel = ({}); win.openMsg(m); win.forward(); } },
            { separator: true },
            { label: rows[0].seen ? qsTr("Mark as unread") : qsTr("Mark as read"), icon: "mail", hint: "U", enabled: real, action: function () { win.flag(rows, "seen", !rows[0].seen, false); } },
            { label: rows[0].flagged ? qsTr("Remove star") : qsTr("Star"), icon: "star", hint: "S", enabled: real, action: function () { win.flag(rows, "flagged", !rows[0].flagged, false); } },
            { label: qsTr("Flag"), icon: "star", hint: "L", items: win.flagMenu(rows) },
            { label: m.snz ? qsTr("Unsnooze") : qsTr("Snooze"), icon: "clock", hint: "B", items: m.snz ? undefined : win.snoozeMenu(rows), action: m.snz ? function () { win.unsnooze(rows); } : undefined },
            { label: qsTr("Remind me"), icon: "bell", hint: "H", items: win.remindMenu(rows) },
            { label: (win.marks.muted || {})[m.thread || m.mid] ? qsTr("Unmute conversation") : qsTr("Mute conversation"), icon: "sound", hint: "M", action: function () { win.toggleMute(rows); } },
            { separator: true },
            { label: qsTr("Archive"), icon: "box", hint: "E", enabled: real && !!win.archiveOf(m.acct), action: function () { win.archive(rows); } },
            { label: qsTr("Move to"), icon: "folder", hint: "V", enabled: real, items: win.moveMenuRows(rows) },
            { label: win.allJunk(rows) ? qsTr("Not junk") : qsTr("Junk"), icon: "warn", hint: "!", enabled: real && !!win.useFolder(m.acct, "junk"), action: function () { win.junk(rows); } },
            { separator: true },
            { label: win.vipSet[e] ? qsTr("Remove %1 from VIPs").arg(win.who(m.from)) : qsTr("Add %1 to VIPs").arg(win.who(m.from)), icon: "heart", enabled: e.length > 0, action: function () { win.toggleVip(e); } },
            { label: qsTr("Block %1…").arg(e), icon: "shield", enabled: e.length > 0, action: function () { win.blockSender(e, true); } },
            { label: qsTr("Make a rule from this…"), icon: "filter", enabled: e.length > 0, action: function () { win.ruleFrom(m); } },
            { label: qsTr("Save as .eml…"), icon: "dl", hint: "Ctrl+S", enabled: one && real, action: function () { win.saveEml(m); } },
            { separator: true },
            { label: qsTr("Delete"), icon: "trash", hint: "Del", danger: true, enabled: real, action: function () { win.trash(rows); } }
        ];
        if (m.rem) out.unshift({ label: qsTr("Done — remove the reminder"), icon: "check", action: function () { win.dropReminder(m.rem); } }, { separator: true });
        return out;
    }
    function moreRows() {
        return [
            { label: qsTr("Add an account…"), icon: "plus", action: function () { win.openSheet("setup"); } },
            { label: qsTr("Account settings…"), icon: "user", enabled: !!win.curAcct, action: function () { win.openAccount(win.curAcct); } },
            { label: qsTr("Preferences…"), icon: "gear", action: function () { win.openSheet("prefs"); } },
            { label: qsTr("Rules…"), icon: "filter", action: function () { win.openSheet("rules"); } },
            { label: qsTr("Templates…"), icon: "note", action: function () { win.openSheet("templates"); } },
            { label: qsTr("VIPs…"), icon: "heart", action: function () { win.openSheet("vip"); } },
            { label: qsTr("Blocked senders…"), icon: "shield", action: function () { win.openSheet("blocked"); } },
            { separator: true },
            { label: qsTr("Check for new mail"), icon: "refresh", hint: "F5", action: function () { win.checkAll(); } },
            { label: qsTr("Open a saved message (.eml)…"), icon: "document-open-symbolic", hint: "Ctrl+O", action: function () { win.openEml(); } },
            { label: qsTr("Print this message…"), icon: "printer", hint: "Ctrl+P", enabled: !!win.body, action: function () { win.printMsg(); } },
            { label: qsTr("Mark all here as read"), icon: "check", enabled: win.unreadHere > 0 && !win.virtualFolder, action: function () { win.markFolderRead(win.acctId, win.folder); } },
            { label: qsTr("Keyboard shortcuts"), icon: "kb", hint: "?", action: function () { win.openSheet("keys"); } },
            { separator: true },
            { label: qsTr("Open Thunderbird"), icon: "mail", action: function () { Quickshell.execDetached(["sh", "-c", "command -v thunderbird >/dev/null && exec thunderbird"]); } }
        ];
    }

    // ══ IPC ═════════════════════════════════════════════════════════════════════════════════════
    Connections {
        target: Bus
        function onMailOpenChanged() {
            if (!Bus.mailOpen) return;
            var again = win.started;
            win.firstOpen();
            // mail-fix2 HF3: a background check or push may have brought mail in (and toasted it) while the window was
            // closed; opening Mail brings the open folder up to date instead of showing the old list for minutes
            if (again && win.booted && win.curAcct && !win.serverResults) win.sync();
        }
    }
    readonly property var ipcDoor: ipcH      // AppDoors.qml holds the target and calls in here (AppSlot.qml)
    IpcHandler {
        id: ipcH
        enabled: false
        target: "mail"
        function ready(): string { return "ready"; }
        function engage(): string { Bus.mailOpen = true; win.firstOpen(); return "mail"; }
        function dismiss(): string { Bus.mailOpen = false; return "hidden"; }
        function reload(): string { win.started = true; win.boot(function () { win.loadAccounts(true); }); return "reloading"; }
        // a mailto: link (or a bare address) from nyxus-mail / the browser
        function compose(url: string): string {
            Bus.mailOpen = true; win.firstOpen();
            win.boot(function () { win.compose(url.length ? (/^mailto:/i.test(url) ? ML.mailto(url) : { to: url }) : null); });
            return "compose";
        }
        function openeml(path: string): string { Bus.mailOpen = true; win.firstOpen(); win.boot(function () { win.openEmlPath(path); }); return "opening"; }
        function folder(name: string): string { if (!win.curAcct && name.charAt(0) !== "@") return "no account"; win.openFolder(win.acctId, name); return win.folder; }
        function account(i: int): string { if (i < 0 || i >= win.accounts.length) return "no account"; win.openFolder(win.accounts[i].id, "INBOX"); return win.accounts[i].email; }
        function select(i: int): string { win.selectAt(i, 0); return win.curKey; }
        function setfilter(f: string): string { win.filter = f; return String(win.shown.length); }
        function search(q: string): string { searchField.text = q; win.query = q; if (win.serverResults && !q.length) win.clearSearch(); return String(win.shown.length); }
        function serversearch(q: string): string { searchField.text = q; win.query = q; win.serverSearch(); return "asked"; }
        function setsheet(s: string): string { if (s === "none") win.closeSheet(); else if (s === "account") win.openAccount(win.curAcct); else win.openSheet(s); return win.sheet; }
        function setpref(k: string, v: string): string { var val = v === "true" ? true : v === "false" ? false : isNaN(Number(v)) ? v : Number(v); win.setPref(k, val); return JSON.stringify(win.prefs); }
        function key(name: string, mods: string): string {
            var map = { "N": Qt.Key_N, "R": Qt.Key_R, "F": Qt.Key_F, "U": Qt.Key_U, "S": Qt.Key_S, "E": Qt.Key_E, "M": Qt.Key_M, "Delete": Qt.Key_Delete, "Down": Qt.Key_Down, "Up": Qt.Key_Up,
                        "F5": Qt.Key_F5, "Escape": Qt.Key_Escape, "Return": Qt.Key_Return, "A": Qt.Key_A, "1": Qt.Key_1, "2": Qt.Key_2, "0": Qt.Key_0, "O": Qt.Key_O, "End": Qt.Key_End, "P": Qt.Key_P, "B": Qt.Key_B, "V": Qt.Key_V, "L": Qt.Key_L, "H": Qt.Key_H, "J": Qt.Key_J, "K": Qt.Key_K, "Home": Qt.Key_Home, "Z": Qt.Key_Z };
            var txt = name === "?" || name === "#" || name === "!" || name === "/" ? name : "";
            if (map[name] === undefined && !txt) return "unknown key";
            var m = (mods.indexOf("ctrl") >= 0 ? Qt.ControlModifier : 0) | (mods.indexOf("shift") >= 0 ? Qt.ShiftModifier : 0);
            return win.onKey(txt ? 0 : map[name], m, txt) ? "handled" : "not handled";
        }
        function answer(id: string): string { if (!ask.shown) return "no question"; ask.pick(id); return "answered " + id; }
        function setup(name: string, addr: string, pw: string): string { win.openSheet("setup"); win.setupPart().fill(name, addr, pw); return "filled"; }
        function setupnext(): string { win.setupPart().next(); return "next"; }
        function setupstep(st: string): string { win.setupPart().step = st; win.setupPart().err = ""; return st; }
        function setupservers(ih: string, ip: string, sh: string, sp: string, sec: string): string { win.setupPart().advanced = true; win.setupPart().setServers(ih, ip, sec, sh, sp, sec); return "servers"; }
        function setupclient(c: string): string { win.setupPart().setClient(c); return "client"; }
        function signin(): string { win.setupPart().signIn(); return "signing in"; }
        function setpass(pw: string): string { win.setupPart().setPass(pw); return "set"; }
        function composeset(field: string, v: string): string {
            if (!win.composeOn) return "no compose";
            if (field === "body") win.composer.setBody(v); else if (field === "selectall") win.composer.selectAllBody(); else if (field === "word") win.composer.selectWordAt(Number(v));
            else if (field === "fmt") win.composer.fmt(v); else if (field === "rich") win.composer.setRich(v === "true"); else if (field === "list") win.composer.wrapLines("<ul>", "</ul>", "ul");
            else if (field === "attach") win.composer.addFiles([v]); else if (field === "picture") win.composer.insertPictures([v]); else if (field === "follow") win.composer.followUp = v === "true";
            else if (field === "spellnow") win.composer.checkSpelling();
            else if (field === "typeto") win.composer.typeTo(v); else if (field === "pickhit") win.composer.pickHit(Number(v));
            else return "unknown field";
            return JSON.stringify(win.composer.snapshot());
        }
        function composestate(): string { return win.composeOn ? JSON.stringify(win.composer.snapshot()) : "{}"; }
        function send(when: string): string { if (!win.composeOn) return "no compose"; if (when === "now") win.composer.sendNow(); else win.trySend(win.composer.read(), Date.now() + Number(when) * 1000); return "sending"; }
        function undo(): string { win.undoSend(); return "undone"; }
        function undomove(): string { return win.undoMove() ? "undoing" : "nothing to undo"; }
        function closecompose(): string { win.closeCompose(true); return "closed"; }
        function act(what: string, arg: string): string {
            var t = win.targets;
            if (what === "snooze") win.snooze(t, Date.now() + Number(arg) * 1000);
            else if (what === "remind") win.remind(t, Date.now() + Number(arg) * 1000);
            else if (what === "flag") win.colourFlag(t, Number(arg));
            else if (what === "mute") win.toggleMute(t);
            else if (what === "vip") win.toggleVip(t.length ? t[0].from.email : "");
            else if (what === "block") win.blockSender(t.length ? t[0].from.email : "", true);
            else if (what === "unsub") win.showUnsub();
            else if (what === "link") win.openLink(arg);
            else if (what === "att") { if (win.body && win.body.attachments[Number(arg)]) win.openAttachment(win.body.attachments[Number(arg)], false); }
            else if (what === "quick") win.quickReply(/^[0-9]+$/.test(arg) ? (win.prefs.quickReplies[Number(arg)] || "") : arg);
            else if (what === "rulesave") win.sheetsPart().saveRules();
            else if (what === "saveeml") win.saveEml(win.curMsg, arg);
            else if (what === "rulesrun") win.runRulesNow();
            else if (what === "identity") { win.setupPart().addIdentity(); win.setupPart().setId(win.setupPart().ids.length - 1, "email", arg); win.setupPart().saveAcct(); }
            else if (what === "rule") { if (t.length) win.ruleFrom(t[0]); }
            else if (what === "archive") win.archive();
            else if (what === "due") dueT.triggered();
            else if (what === "sendqueue") win.sendQueue();
            else if (what === "check") checkT.triggered();
            else if (what === "notify") win.notifyNew([{ account: win.acctId, folder: "INBOX", uid: Number(arg), from: { name: "Ada Lovelace", email: "ada@example.org" }, subject: "Fence notification", snippet: "A test card" }]);
            else if (what === "prompt") win.sheetsPart().promptDone(true);
            else if (what === "promptset") win.sheetsPart().setPromptText(arg);
            else return "unknown action";
            return "done";
        }
        function menu(which: string): string {
            var rows = which === "msg" && win.curMsg ? win.msgMenu(win.curMsg) : which === "search" ? win.searchMenu() : which === "acct" && win.curAcct ? win.acctMenu(win.curAcct)
                     : which === "from" && win.composeOn ? win.composer.fromMenu()
                     : which === "folder" && win.curFolderRow ? win.folderMenu(win.acctId, win.curFolderRow) : win.moreRows(), out = [];
            for (var i = 0; i < rows.length; i++) if (rows[i].enabled !== false) out.push(rows[i].separator ? "|" : String(rows[i].label) + (rows[i].items ? " >" : ""));
            return out.join(" / ");
        }
        // fence: run a row of a real menu by its label path ("Colour>Copper"), exactly as a click on it would
        function menurun(which: string, path: string): string {
            var rows = which === "msg" && win.curMsg ? win.msgMenu(win.curMsg) : which === "search" ? win.searchMenu() : which === "acct" && win.curAcct ? win.acctMenu(win.curAcct)
                     : which === "folder" && win.curFolderRow ? win.folderMenu(win.acctId, win.curFolderRow) : win.moreRows();
            var parts = path.split(">");
            for (var p = 0; p < parts.length; p++) {
                var row = null;
                for (var i = 0; i < rows.length; i++) if (!rows[i].separator && rows[i].enabled !== false && String(rows[i].label) === parts[p]) { row = rows[i]; break; }
                if (!row) return "no row " + parts[p];
                if (p === parts.length - 1) { if (row.action) row.action(); return "ran " + path; }
                rows = typeof row.items === "function" ? row.items() : (row.items || []);
            }
            return "nothing";
        }
        function bench(frames: int): string { benchAnim.start(frames); return "running"; }
        function benchresult(): string { return win.benchResult; }
        function state(): string {
            return JSON.stringify({ open: Bus.mailOpen, booted: win.booted, accounts: win.accounts.map(function (a) { return a.email + "|" + a.secretIn + "|" + a.provider + "|" + (a.label || "") + "|" + (a.colour || 0); }), acct: win.acctId, folder: win.folder,
                                    folders: (win.folders[win.acctId] || []).map(function (f) { return f.label + ":" + f.use + ":" + (f.unread || 0) + "/" + (f.total || 0) + (f.group ? ":" + f.group : ""); }),
                                    shown: win.shown.length, msgs: win.msgs.length, cur: win.curMsg ? win.curMsg.subject : "", sel: win.selRows.length, filter: win.filter, chips: win.parsedQuery.chips,
                                    body: win.body ? { subject: win.body.subject, blocked: win.body.blocked, atts: win.body.attachments.map(function (a) { return a.name + (a.risky ? "!" : ""); }), remote: win.showRemote, original: win.original, unsub: win.body.unsub ? win.body.unsub.how : "", deceptive: Object.keys(win.body.deceptive || {}).length, labels: win.curMsg ? (win.curMsg.labels || []) : [] } : null,
                                    bodyError: win.bodyError, listError: win.listError, syncing: win.syncing, sheet: win.sheet, compose: win.composeOn, readOpen: win.readOpen,
                                    drafts: win.drafts.length, outbox: win.outbox.length, undo: win.undoLeft, undoMove: win.moveUndo ? win.moveUndo.label + " " + win.moveUndoLeft + "s" : "", notice: win.notice, ask: ask.shown ? ask.title : "", prefs: win.prefs,
                                    marks: { flags: Object.keys(win.marks.flags || {}).length, muted: Object.keys(win.marks.muted || {}).length, snooze: (win.marks.snooze || []).length, remind: (win.marks.remind || []).length },
                                    vip: win.vip, blocked: win.blocked, rules: win.rules.length, templates: win.templates.length, searches: win.searches.map(function (s) { return s.name; }),
                                    conn: win.conn, unread: win.inboxUnread, badge: Bus.mailUnread, pushOn: win.pushOn, defaultMailer: win.defaultMailer,
                                    setup: win.setupPart().snapshot(), lanes: { net: net.active, reading: reading.active, local: local.active } });
        }
    }

    // ══ VIEW ════════════════════════════════════════════════════════════════════════════════════
    component Tool: AppGhost { compact: true }
    component Avatar: Rectangle { property color swaInk: Theme.swaFill(win.tone(av.email), 0.22); SwaPool {}
        id: av
        property string name: ""
        property string email: ""
        property real size: 36
        width: av.size; height: av.size; radius: av.size / 2
        color: Theme.mxBleed ? "transparent" : Theme.soften(win.tone(av.email), 0.22)
        border.width: Theme.hair
        border.color: Theme.mxBleed ? "transparent" : win.tone(av.email)
        Text { textFormat: Text.PlainText;
            anchors.centerIn: parent
            text: win.initials(av.name, av.email)
            color: Theme.swaTextValue
            font.family: Theme.fUi
            font.pixelSize: Math.round(av.size * 0.38)
            font.weight: Font.DemiBold
            renderType: Theme.textCrisp
        }
    }
    component Label: Text { textFormat: Text.PlainText;
        color: Theme.swaTextSoft
        font.family: Theme.fUi
        font.pixelSize: Theme.tLabel
        renderType: Theme.textCrisp
        elide: Text.ElideRight
    }
    component Chip: Rectangle { property color swaInk: Theme.swaFill(chp.tint, Theme.aWash); SwaPool {}
        id: chp
        property string text: ""
        property color tint: Theme.swaAccInk
        property bool closable: false
        signal closed()
        implicitWidth: chpRow.implicitWidth + Theme.s3 * 2
        implicitHeight: 22
        radius: 11
        color: Theme.mxBleed ? "transparent" : Theme.soften(chp.tint, Theme.aWash)
        border.width: Theme.hair
        border.color: Theme.mxBleed ? "transparent" : Theme.soften(chp.tint, Theme.aRim)
        RowLayout {
            id: chpRow
            anchors.centerIn: parent
            spacing: Theme.s2
            Text { textFormat: Text.PlainText; text: chp.text; color: Theme.swaTextValue; font.family: Theme.fUi; font.pixelSize: Theme.tCaption + 1; renderType: Theme.textCrisp; elide: Text.ElideRight; Layout.maximumWidth: 180 }
            NyxIcon { visible: chp.closable; name: "x"; size: 10; color: chX.hovered ? Theme.swaTextValue : Theme.swaTextSoft; HoverHandler { id: chX } TapHandler { onTapped: chp.closed() } }
        }
    }
    // ── the centerpiece (t0102) ──────────────────────────────────────────────────────────────────
    // Light on the one glass, never a second surface: velvet plum (Theme.calTodayPool) that is gone before it meets an
    // edge, and the look's own white. Nothing here runs at rest; what moves takes its time from the Theme, so Reduce
    // motion stills it.
    // A pool of velvet plum, lit from above: the ground a crest or an emblem stands on.
    component PlumPool: Rectangle {
        id: pp
        property real lift: 0                // 0 at rest .. 1 under the hand
        radius: pp.width / 2; antialiasing: true
        gradient: Gradient {
            GradientStop { position: 0; color: Theme.soften(Theme.calTodayPool, Theme.mxBleed ? 0.3 * pp.lift : 0.78 + 0.2 * pp.lift) }
            GradientStop { position: 1; color: Theme.soften(Theme.calTodayPool, Theme.mxBleed ? 0.3 * pp.lift : 0.16 + 0.14 * pp.lift) } }
        // T-0218: matte on the black glass: a ring in the wine line, no lit ball
        border.width: Theme.mxBleed ? Theme.hair : 0
        border.color: Theme.highContrast ? Theme.hcEdge : pp.lift > 0 ? Theme.wineGraph : Theme.wineLine
    }
    // The sender's crest on the reading stage: the monogram on its pool. Only a VIP wears a ring: a ring marks the chosen.
    component Crest: Item {
        id: cr
        property string name: ""
        property string email: ""
        property bool vip: false
        property real size: 48
        implicitWidth: cr.size; implicitHeight: cr.size
        PlumPool { anchors.fill: parent }
        Rectangle {
            visible: cr.vip
            anchors.fill: parent; anchors.margins: -Theme.s1 - 1
            radius: width / 2; antialiasing: true
            color: "transparent"; border.width: Theme.hair; border.color: Theme.swaAccInk
        }
        Text { textFormat: Text.PlainText
            anchors.centerIn: parent
            text: win.initials(cr.name, cr.email)
            color: Theme.swaTextValue
            font.family: Theme.fUiTitle; font.pixelSize: Math.round(cr.size * 0.36); font.weight: Font.Medium
            renderType: Theme.textCrisp
        }
    }
    // An empty place says what it is with one glyph on a pool: the same hand in the list and on the stage.
    component Emblem: Item {
        id: em
        property string icon: "mail"
        property color ink: Theme.swaTextValue
        property real size: 72
        implicitWidth: em.size; implicitHeight: em.size
        PlumPool { anchors.fill: parent }
        NyxIcon { anchors.centerIn: parent; name: em.icon; size: Math.round(em.size * 0.42); color: em.ink }
    }

    readonly property int pl: Math.max(0, Math.min(3, win.prefs.previewLines))
    readonly property string density: win.prefs.density
    readonly property int rowH: win.density === "compact" ? 36 + win.pl * 15 : win.density === "roomy" ? 62 + win.pl * 17 : 52 + win.pl * 16
    readonly property bool showAvatar: win.density !== "compact"
    readonly property bool multiAcct: win.folder === "@all" || (win.virtualFolder && win.accounts.length > 1) || (!!win.serverResults && !!win.parsedQuery.everywhere)

    ColumnLayout {
        id: keyHost
        anchors.fill: parent
        spacing: Theme.s3
        focus: true
        Keys.onPressed: function (ev) { ev.accepted = win.onKey(ev.key, ev.modifiers, ev.text); if (ev.accepted) win.keyNav = true; }
        onVisibleChanged: if (visible) win.firstOpen()
        Component.onCompleted: if (Bus.mailOpen) win.firstOpen()

        // ── toolbar ──
        AppBar {
            id: bar
            Layout.fillWidth: true
            Tool { visible: win.hasMail; icon: "pen"; mark: qsTr("New"); tip: qsTr("New message"); keys: "Ctrl+N"; onTapped: win.compose(null) }
            Tool { visible: win.hasMail; icon: "refresh"; on: win.syncing; tip: win.syncedAt ? qsTr("Check for new mail (last %1)").arg(Qt.formatTime(new Date(win.syncedAt), Prefs.timeFmt)) : qsTr("Check for new mail"); keys: "F5"; onTapped: win.checkAll() }
            AppDiv { visible: win.hasMail }
            Tool { visible: win.hasMail; icon: "undo"; tip: qsTr("Reply"); keys: "R"; onTapped: win.reply(false) }
            Tool { visible: win.hasMail; icon: "layers"; tip: qsTr("Reply all"); keys: "Shift+R"; onTapped: win.reply(true) }
            Tool { visible: win.hasMail; icon: "redo"; tip: qsTr("Forward"); keys: "F"; onTapped: win.forward() }
            AppDiv { visible: win.hasMail }
            Tool { visible: win.hasMail; icon: "box"; tip: qsTr("Archive"); keys: "E"; onTapped: win.archive() }
            Tool { visible: win.hasMail; icon: "trash"; tip: win.folderUse === "trash" ? qsTr("Delete for good") : qsTr("Delete"); keys: "Del"; onTapped: win.trash() }
            Tool { visible: win.hasMail; icon: "warn"; tip: win.folderUse === "junk" ? qsTr("Not junk") : qsTr("Junk"); keys: "!"; onTapped: win.junk() }
            Tool { visible: win.hasMail; id: moveBtn; icon: "folder"; tip: qsTr("Move to…"); keys: "V"; onTapped: { var r = win.moveMenuRows(win.targets); if (r.length) win.menuAt(moveBtn, qsTr("Move to"), r); } }
            AppDiv { visible: win.hasMail }
            Tool { visible: win.hasMail; icon: "mail"; on: !!win.curMsg && !win.curMsg.seen; tip: win.curMsg && !win.curMsg.seen ? qsTr("Mark as read") : qsTr("Mark as unread"); keys: "U"; onTapped: win.toggleRead() }
            Tool { visible: win.hasMail; icon: "star"; on: !!win.curMsg && win.curMsg.flagged; tip: qsTr("Star"); keys: "S"; onTapped: win.toggleStar() }
            Tool { visible: win.hasMail; id: flagBtn; icon: "filter"; tip: qsTr("Flag with a colour"); keys: "L"; onTapped: if (win.targets.length) win.menuAt(flagBtn, qsTr("Flag"), win.flagMenu(win.targets)) }
            Tool { visible: win.hasMail; id: snzBtn; icon: "clock"; tip: qsTr("Snooze"); keys: "B"; onTapped: if (win.targets.length) win.menuAt(snzBtn, qsTr("Snooze until"), win.snoozeMenu(win.targets)) }
            trailing: [
                SetField {
                    id: searchField
                    visible: win.accounts.length > 0
                    Layout.preferredWidth: Theme.px(Math.max(220, Math.min(340, win.width * 0.22)))
                    placeholder: qsTr("Search — try from: or has:attachment")
                    onEdited: function (t) { win.query = t; if (win.serverResults && !t.length) win.clearSearch(); }
                    onAccepted: { if (win.query.trim().length) win.serverSearch(); win.takeKeys(); }
                    Keys.onPressed: function (ev) { if (ev.key === Qt.Key_Escape) { win.clearSearch(); win.takeKeys(); ev.accepted = true; } }
                },
                Tool { id: sfBtn; visible: win.accounts.length > 0; icon: "chevd"; tip: qsTr("Search filters"); onTapped: win.menuAt(sfBtn, qsTr("Search"), win.searchMenu()) },
                Tool { id: moreBtn; icon: "more"; tip: qsTr("More"); onTapped: win.menuAt(moreBtn, qsTr("Mail"), win.moreRows()) }
            ]
        }

        // ── something is wrong with the list of accounts or the saved passwords ──
        Repeater {
            model: (win.acctsLost ? [] : win.stores).concat(win.storeNotes)
            delegate: RowLayout {
                id: storeBar
                required property var modelData
                readonly property bool past: !win.storeNow(storeBar.modelData)
                Layout.fillWidth: true
                Layout.leftMargin: Theme.s4
                Layout.rightMargin: Theme.s4
                spacing: Theme.s3
                NyxIcon { name: "warn"; size: 16; color: Theme.swaWarnMi; Layout.alignment: Qt.AlignTop }
                Text { textFormat: Text.PlainText; Layout.fillWidth: true; wrapMode: Text.Wrap; text: win.storeWords(storeBar.modelData); color: Theme.swaTextValue; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; renderType: Theme.textCrisp }
                SetButton { small: true; Layout.alignment: Qt.AlignTop; text: storeBar.past ? qsTr("OK") : qsTr("Try again")
                    onClicked: if (storeBar.past) win.storeNotes = win.storeNotes.filter(function (s) { return s.file !== storeBar.modelData.file || s.state !== storeBar.modelData.state; }); else win.checkStores() }
            }
        }

        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 0

            // ── the rail: smart folders, accounts and folders ──
            ColumnLayout {
              id: railCol
              Layout.fillHeight: true
              Layout.fillWidth: false
              visible: win.accounts.length > 0
              spacing: Theme.s4
              // T-0264: the week stands at the rail's foot as long as the folders keep room of their own above it
              readonly property bool footed: Theme.mxBleed && railCol.height >= 520
              AppRail {
                Layout.fillHeight: true
                AppNav { visible: win.accounts.length > 1; icon: "mail"; label: qsTr("All inboxes"); count: win.unreadTotal ? String(win.unreadTotal) : ""; badge: win.unreadTotal > 0; current: win.folder === "@all"; onTapped: win.openFolder(win.acctId, "@all") }
                AppNav { visible: win.vip.length > 0; icon: "heart"; label: qsTr("VIP"); current: win.folder === "@vip"; onTapped: win.openFolder(win.acctId, "@vip") }
                AppNav { icon: "star"; label: qsTr("Flagged"); current: win.folder === "@flagged"; onTapped: win.openFolder(win.acctId, "@flagged") }
                AppNav { visible: (win.marks.snooze || []).length > 0; icon: "clock"; label: qsTr("Snoozed"); count: String((win.marks.snooze || []).length); current: win.folder === "@snoozed"; onTapped: win.openFolder(win.acctId, "@snoozed") }
                AppNav { visible: win.outbox.length > 0 || win.outboxBad !== 0; icon: "next"; label: qsTr("Scheduled"); count: win.outbox.length ? String(win.outbox.length) : ""; current: win.folder === "@scheduled"; onTapped: win.openFolder(win.acctId, "@scheduled") }
                AppNav { visible: (win.marks.remind || []).length > 0; icon: "bell"; label: qsTr("Follow-ups"); count: String((win.marks.remind || []).length); current: win.folder === "@followups"; onTapped: win.openFolder(win.acctId, "@followups") }
                AppNav { visible: win.drafts.length > 0 || win.draftsBad !== 0; icon: "pen"; label: qsTr("Unsent drafts"); count: win.drafts.length ? String(win.drafts.length) : ""; current: win.folder === "@drafts"; onTapped: win.openFolder(win.acctId, "@drafts") }
                Repeater {
                    model: win.searches
                    delegate: AppNav {
                        id: sn
                        required property var modelData
                        required property int index
                        Layout.fillWidth: true
                        icon: "search"; label: sn.modelData.name
                        current: win.folder === "@s:" + sn.index
                        onTapped: win.openFolder(win.acctId, "@s:" + sn.index)
                        TapHandler {
                            acceptedButtons: Qt.RightButton
                            onTapped: function (ep) {
                                var g = sn.mapToItem(null, ep.position.x, ep.position.y);
                                Menu.openAtPointer([
                                    { label: qsTr("Rename…"), icon: "pen", action: function () { win.askText({ title: qsTr("Rename this search"), label: sn.modelData.query, text: sn.modelData.name, accept: qsTr("Rename") }, function (t) { var l = win.searches.slice(); l[sn.index] = { name: String(t).trim() || sn.modelData.name, query: sn.modelData.query }; win.saveList("searches", l); }); } },
                                    { label: qsTr("Remove from the list"), icon: "x", danger: true, action: function () { var l = win.searches.slice(); l.splice(sn.index, 1); win.saveList("searches", l); if (win.folder.indexOf("@s:") === 0) win.openFolder(win.acctId, "INBOX"); } }
                                ], null, sn.modelData.name, win.x + g.x, win.y + g.y);
                            }
                        }
                    }
                }
                Repeater {
                    model: win.accounts
                    delegate: ColumnLayout {
                        id: acctCol
                        required property var modelData
                        readonly property var fl: win.folders[acctCol.modelData.id] || []
                        readonly property var cn: win.conn[acctCol.modelData.id] || null
                        property bool folded: false
                        Layout.fillWidth: true
                        spacing: 0
                        // the account's header: colour, name, state; click folds, right-click for the menu
                        Item {
                            id: ah
                            Layout.fillWidth: true
                            Layout.preferredHeight: 34
                            Layout.topMargin: Theme.s3
                            Rectangle { id: dot; x: Theme.s4; anchors.verticalCenter: parent.verticalCenter; width: 8; height: 8; radius: 4; color: win.toneAt(acctCol.modelData.colour) }
                            Text { textFormat: Text.PlainText;
                                anchors.left: dot.right; anchors.leftMargin: Theme.s3; anchors.right: stateIcon.left; anchors.rightMargin: Theme.s2
                                anchors.verticalCenter: parent.verticalCenter
                                text: win.acctName(acctCol.modelData)
                                color: ahHov.hovered ? Theme.swaTextValue : Theme.swaTextSoft
                                font.family: Theme.fUi; font.pixelSize: Theme.tLabel; font.weight: Font.DemiBold; font.letterSpacing: 0.4
                                elide: Text.ElideRight; renderType: Theme.textCrisp
                            }
                            NyxIcon {
                                id: stateIcon
                                anchors.right: chev.left; anchors.rightMargin: Theme.s2; anchors.verticalCenter: parent.verticalCenter
                                name: "warn"; size: 12; color: Theme.swaWarnMi
                                visible: !!acctCol.cn && acctCol.cn.state === "offline"
                            }
                            NyxIcon { id: chev; anchors.right: parent.right; anchors.rightMargin: Theme.s4; anchors.verticalCenter: parent.verticalCenter; name: acctCol.folded ? "chev" : "chevd"; size: 12; color: Theme.swaTextLabel; opacity: ahHov.hovered ? 1 : 0.5 }
                            HoverHandler { id: ahHov }
                            KitTip { mx: Theme.mx; hovered: ahHov.hovered; text: acctCol.cn && acctCol.cn.state === "offline" ? acctCol.cn.error + (acctCol.cn.retry ? " " + qsTr("Trying again in %1 s.").arg(acctCol.cn.retry) : "") : acctCol.modelData.email + (acctCol.cn && acctCol.cn.state === "online" && win.pushOn ? "  ·  " + qsTr("push on") : "") }
                            TapHandler { onTapped: acctCol.folded = !acctCol.folded }
                            TapHandler { acceptedButtons: Qt.RightButton; onTapped: function (ep) { var g = ah.mapToItem(null, ep.position.x, ep.position.y); Menu.openAtPointer(win.acctMenu(acctCol.modelData), null, acctCol.modelData.email, win.x + g.x, win.y + g.y); } }
                        }
                        Repeater {
                            model: acctCol.folded ? [] : acctCol.fl
                            delegate: ColumnLayout {
                                id: fwrap
                                required property var modelData
                                required property int index
                                Layout.fillWidth: true
                                spacing: 0
                                AppNav {
                                    visible: fwrap.modelData.group === "labels" && (fwrap.index === 0 || acctCol.fl[fwrap.index - 1].group !== "labels")
                                    cap: qsTr("Labels")
                                }
                                AppNav {
                                    id: fnav
                                    readonly property var f: fwrap.modelData
                                    readonly property bool isDrop: dropHere.containsDrag
                                    Layout.fillWidth: true
                                    icon: win.folderGlyph(fnav.f.use)
                                    label: (fnav.f.depth ? "   ".repeat(fnav.f.depth) : "") + fnav.f.label
                                    count: fnav.f.unread > 0 && fnav.f.use !== "trash" && fnav.f.use !== "sent" && fnav.f.use !== "junk" ? String(fnav.f.unread) : (fnav.f.use === "drafts" && fnav.f.total ? String(fnav.f.total) : "")
                                    badge: fnav.f.use === "inbox" && fnav.f.unread > 0
                                    current: win.acctId === acctCol.modelData.id && win.folder === fnav.f.name || fnav.isDrop
                                    onTapped: win.openFolder(acctCol.modelData.id, fnav.f.name)
                                    DropArea {
                                        id: dropHere
                                        anchors.fill: parent
                                        keys: ["nyxus-mail-msg"]
                                        onDropped: function (drop) {
                                            var rows = ghost.rows.filter(function (m) { return m.acct === acctCol.modelData.id; });
                                            if (!rows.length) { win.say(qsTr("Messages move within one account.")); return; }
                                            win.move(rows, fnav.f.name);
                                            drop.accept();
                                        }
                                    }
                                    TapHandler {
                                        acceptedButtons: Qt.RightButton
                                        onTapped: function (ep) { var g = fnav.mapToItem(null, ep.position.x, ep.position.y); Menu.openAtPointer(win.folderMenu(acctCol.modelData.id, fnav.f), null, fnav.f.label, win.x + g.x, win.y + g.y); }
                                    }
                                }
                            }
                        }
                    }
                }
                AppNav { icon: "plus"; label: qsTr("Add an account…"); onTapped: win.openSheet("setup") }
                // one-surface-1212: Mail's one drawing: the week's arrivals in the open list, a column a day, today on the
                // right (the Vitals strip, as in Notes), and how much is unread
                AppNav { cap: qsTr("This week"); visible: Theme.mxBleed && !railCol.footed }
                AppWeek { visible: Theme.mxBleed && !railCol.footed; counts: win.weekCounts; note: win.weekNote }
              }
              MailFoot { visible: railCol.footed; Layout.fillWidth: true; app: win; any: win.msgs.length > 0 }
            }

            // ── the list and the message: right, below, or one at a time ──
            GridLayout {
                id: mainGrid
                Layout.fillWidth: true
                Layout.fillHeight: true
                visible: win.accounts.length > 0 || win.fileOpen
                columns: win.prefs.pane === "bottom" ? 1 : 2
                rowSpacing: Theme.s3
                columnSpacing: Theme.mxBleed ? Theme.s5 : 0
                Item {
                    id: listBox
                    visible: !(win.prefs.pane === "off" && win.readOpen) && !win.fileOpen
                    Layout.fillWidth: win.prefs.pane !== "right"
                    Layout.preferredWidth: win.prefs.pane === "right" ? Theme.px(Math.max(300, Math.min(460, win.width * 0.33))) : -1
                    Layout.fillHeight: win.prefs.pane !== "bottom"
                    Layout.preferredHeight: win.prefs.pane === "bottom" ? Theme.px(Math.max(220, mainGrid.height * 0.42)) : -1
                    // T-0218: the list stands in the Board's frame, its folder and what is unread in the line
                    BoardFrame {
                        id: listFrame
                        anchors.fill: parent
                        pool: false
                        title: win.serverResults ? qsTr("Search results") : win.folderLabel
                        note: win.syncing ? qsTr("Checking…") : win.unreadHere && !win.virtualFolder ? qsTr("%1 unread").arg(win.unreadHere) : ""
                    }
                    ColumnLayout {
                        anchors.fill: parent
                        anchors.leftMargin: listFrame.on ? Theme.s4 : Theme.s3
                        anchors.rightMargin: anchors.leftMargin
                        anchors.topMargin: listFrame.on ? listFrame.inset + Theme.s3 : 0
                        anchors.bottomMargin: listFrame.on ? Theme.s4 : 0
                        spacing: Theme.s2
                        RowLayout {
                            visible: !listFrame.on
                            Layout.fillWidth: true
                            spacing: Theme.s2
                            Text { textFormat: Text.PlainText;
                                Layout.fillWidth: true
                                text: win.serverResults ? qsTr("Search results") : win.folderLabel
                                color: Theme.swaTextValue
                                font.family: Theme.fUiTitle
                                font.pixelSize: Theme.tTitle
                                renderType: Theme.textCrisp
                                elide: Text.ElideRight
                            }
                            Label { renderType: Theme.textCrisp; text: win.syncing ? qsTr("Checking…") : win.unreadHere && !win.virtualFolder ? qsTr("%1 unread").arg(win.unreadHere) : "" }
                        }
                        // T-0264: what waits here, and today as one line with a point for every message
                        RowLayout {
                            visible: !win.serverResults && win.msgs.length > 0 && listBox.height >= 420
                            Layout.fillWidth: true
                            Layout.topMargin: Theme.s1
                            Layout.bottomMargin: Theme.s2
                            spacing: Theme.s5
                            MailFigure {
                                Layout.fillWidth: false
                                size: Theme.tDisplay
                                value: String(win.unreadHere > 0 ? win.unreadHere : win.msgs.length)
                                word: win.unreadHere > 0 ? qsTr("unread") : qsTr("messages")
                                sub: win.unreadHere > 0 ? qsTr("of %1").arg(win.msgs.length) : ""
                            }
                            MailDay { Layout.fillWidth: true; rows: win.msgs; now: win.nowMs }
                        }
                        AppSeg {
                            Layout.fillWidth: true
                            small: true
                            options: [{ value: "all", label: qsTr("All") }, { value: "unread", label: qsTr("Unread") }, { value: "starred", label: qsTr("Flagged") }, { value: "files", label: qsTr("Files") }]
                            value: win.filter
                            onSelected: function (v) { win.filter = v; }
                        }
                        // search chips
                        Flow {
                            Layout.fillWidth: true
                            visible: win.parsedQuery.chips.length > 0 || win.serverResults
                            spacing: Theme.s2
                            Repeater {
                                model: win.parsedQuery.chips
                                delegate: Chip {
                                    required property var modelData
                                    text: ({ from: qsTr("From"), to: qsTr("To"), subject: qsTr("Subject"), has: qsTr("Has"), is: qsTr("Is"), "in": qsTr("In"), after: qsTr("After"), before: qsTr("Before"), larger: qsTr("Bigger than"), newer_than: qsTr("Newer than"), older_than: qsTr("Older than") })[modelData.k] + " " + modelData.v
                                    closable: true
                                    onClosed: win.dropChip(modelData)
                                }
                            }
                            Chip { visible: win.serverResults; text: qsTr("Server results · Esc"); tint: Theme.swaWeave }
                        }
                        // offline / error banner
                        Rectangle { property color swaInk: Theme.swaSheetInk; SwaPool { worn: false }
                            visible: win.listError.length > 0
                            Layout.fillWidth: true
                            Layout.preferredHeight: errCol.implicitHeight + Theme.s3 * 2
                            radius: Theme.r1
                            color: Theme.mxBleed ? "transparent" : Theme.swaSheetInk
                            border.width: Theme.hair
                            border.color: Theme.mxBleed ? "transparent" : Theme.swaWarnMi
                            RowLayout {
                                id: errCol
                                anchors.fill: parent
                                anchors.margins: Theme.s3
                                spacing: Theme.s2
                                NyxIcon { name: "warn"; size: 16; color: Theme.swaWarnMi }
                                Text { textFormat: Text.PlainText; Layout.fillWidth: true; wrapMode: Text.WordWrap; text: win.listError + " " + qsTr("Showing what's saved on this computer."); color: Theme.swaTextValue; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; renderType: Theme.textCrisp }
                                Tool { mark: qsTr("Retry"); onTapped: win.checkAll() }
                            }
                        }
                        ListView {
                            id: list
                            Layout.fillWidth: true
                            Layout.fillHeight: true
                            clip: true
                            model: win.shown
                            reuseItems: true
                            cacheBuffer: 600
                            boundsBehavior: Flickable.StopAtBounds
                            section.property: "group"
                            section.delegate: Item {
                                required property string section
                                width: list.width; height: 28
                                AppCap { anchors.left: parent.left; anchors.bottom: parent.bottom; anchors.bottomMargin: Theme.s1; label: parent.section }
                            }
                            delegate: Item {
                                id: row
                                required property var modelData
                                required property int index
                                readonly property var m: row.modelData
                                readonly property string k: win.keyOf(row.m)
                                readonly property bool current: row.index === win.curRow
                                readonly property bool picked: !!win.sel[row.k]
                                readonly property bool unread: !row.m.seen || (row.m.count > 1 && row.m.threadUnread)
                                readonly property bool fresh: (row.m.date || 0) > win.freshFloor       // just in: the dot beats
                                property bool lit: false         // the hand has been on this row: it has its light (kept until the row is put away)
                                ListView.onPooled: row.lit = false
                                width: list.width
                                height: win.rowH
                                RoseFace {
                                    plain: true; asRow: true; on: row.current || row.picked; hot: rowHov.hovered; pressed: rowTap.pressed; rowLit: row.current ? 0.45 : 0.28
                                    anchors.fill: parent
                                    anchors.topMargin: 1; anchors.bottomMargin: 1
                                    radius: Theme.r1
                                    color: row.current || row.picked ? Theme.soften(Theme.swaAccFill, row.current ? 0.16 : 0.12) : rowHov.hovered ? Theme.soften(Theme.swaTextValue, rowTap.pressed ? Theme.aWash : Theme.aFaint) : "transparent"
                                    border.width: row.current ? Theme.hair : 0
                                    border.color: Theme.swaLitLook[4]
                                }
                                // the light under the hand (t0102): velvet plum that follows the pointer along the row, deeper under the
                                // finger, and lifts off when the hand leaves; the chosen row keeps a still one at its leading edge. With the
                                // keys in use the chosen row wears the focus ring. Made for a row the first time it is touched or chosen:
                                // the other 5,000 carry nothing.
                                Loader {
                                    anchors.fill: parent
                                    anchors.topMargin: 1; anchors.bottomMargin: 1
                                    active: row.lit || row.current
                                    sourceComponent: Item {
                                        id: rowLight
                                        readonly property real at: rowHov.hovered && width > 0 ? Math.max(0, Math.min(1, rowHov.point.position.x / width)) : 0
                                        readonly property real strength: rowTap.pressed ? 0.62 : rowHov.hovered ? 0.44 : 0.30
                                        Rectangle {
                                            anchors.fill: parent; radius: Theme.r1; antialiasing: true
                                            opacity: rowHov.hovered || row.current ? 1 : 0
                                            Behavior on opacity { NumberAnimation { duration: Theme.durHover; easing.type: Easing.OutCubic } }
                                            gradient: Gradient { orientation: Gradient.Horizontal
                                                GradientStop { position: 0; color: Theme.soften(Theme.calTodayPool, rowHov.hovered ? 0.06 : rowLight.strength) }
                                                GradientStop { position: Math.max(0.001, Math.min(0.999, rowLight.at)); color: Theme.soften(Theme.calTodayPool, rowLight.strength) }
                                                GradientStop { position: 1; color: Theme.soften(Theme.calTodayPool, rowHov.hovered ? 0.06 : 0) } }
                                        }
                                        FocusRing { anchors.fill: parent; radius: Theme.r1; active: row.current && win.keyNav && keyHost.activeFocus }
                                    }
                                }
                                Rectangle {   // the account's colour, when the list mixes accounts
                                    visible: win.multiAcct && win.accounts.length > 1
                                    x: 0; y: Theme.s3; width: 2; height: row.height - Theme.s3 * 2; radius: 1
                                    color: win.acctTone(row.m.acct)
                                }
                                Rectangle {   // unread
                                    id: unreadDot
                                    visible: row.unread
                                    x: Theme.s2 + 1; y: win.showAvatar ? 18 : Theme.px((row.height - 6) / 2 - (win.pl * 7))
                                    width: 6; height: 6; radius: 3
                                    color: Theme.swaAccInk
                                    // just in (t0102): a ring of the same light opens from the dot three times and is gone. Each message
                                    // has its beat once; nothing runs after it, and nothing at all under Reduce motion.
                                    Loader {
                                        anchors.centerIn: parent
                                        active: row.unread && row.fresh && !Theme.stillMotion && win.beaten[row.k] !== true
                                        sourceComponent: Rectangle {
                                            id: beat
                                            width: unreadDot.width; height: unreadDot.height; radius: width / 2; antialiasing: true
                                            color: "transparent"; border.width: Theme.hair; border.color: Theme.swaAccInk
                                            opacity: 0
                                            Component.onCompleted: win.beaten[row.k] = true
                                            ParallelAnimation {
                                                running: true; loops: 3
                                                NumberAnimation { target: beat; property: "scale"; from: 1; to: 3.4; duration: Theme.durCeremony; easing.type: Easing.OutCubic }
                                                NumberAnimation { target: beat; property: "opacity"; from: 0.75; to: 0; duration: Theme.durCeremony; easing.type: Easing.OutQuad }
                                            }
                                        }
                                    }
                                }
                                Avatar { visible: win.showAvatar; x: Theme.s5; y: Theme.s3; size: win.density === "roomy" ? 38 : 34; name: row.m.from ? row.m.from.name : ""; email: row.m.from ? row.m.from.email : "" }
                                ColumnLayout {
                                    anchors.left: parent.left; anchors.leftMargin: win.showAvatar ? Theme.s5 + (win.density === "roomy" ? 38 : 34) + Theme.s3 : Theme.s5
                                    anchors.right: parent.right; anchors.rightMargin: Theme.s3
                                    anchors.top: parent.top; anchors.topMargin: win.density === "compact" ? Theme.s2 : Theme.s3
                                    spacing: 1
                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: Theme.s2
                                        NyxIcon { visible: row.m.vipFrom; name: "heart"; size: 12; color: Theme.swaWeave }
                                        Text { textFormat: Text.PlainText;
                                            Layout.fillWidth: win.density !== "compact"
                                            Layout.maximumWidth: win.density === "compact" ? Theme.px(row.width * 0.32) : 100000
                                            text: win.who(row.m.from) || qsTr("(no sender)")
                                            color: Theme.swaTextValue
                                            font.family: Theme.fUi
                                            font.pixelSize: Theme.tBody
                                            font.weight: row.unread ? Font.DemiBold : Font.Normal
                                            elide: Text.ElideRight
                                            renderType: Theme.textCrisp
                                        }
                                        Text { textFormat: Text.PlainText;
                                            visible: win.density === "compact"
                                            Layout.fillWidth: true
                                            text: row.m.subject || qsTr("(no subject)")
                                            color: row.unread ? Theme.swaTextValue : Theme.swaTextSoft
                                            font.family: Theme.fUi; font.pixelSize: Theme.tLabel
                                            elide: Text.ElideRight; renderType: Theme.textCrisp
                                        }
                                        Rectangle { property color swaInk: Theme.swaSheetInk; SwaPool { worn: false }
                                            visible: row.m.count > 1
                                            implicitWidth: cnt.implicitWidth + 10; implicitHeight: 16; radius: 8
                                            color: Theme.mxBleed ? "transparent" : Theme.swaSheetInk; border.width: Theme.hair; border.color: Theme.mxBleed ? "transparent" : Theme.swaSeamInk
                                            Text { textFormat: Text.PlainText; id: cnt; anchors.centerIn: parent; text: String(row.m.count); color: Theme.swaTextSoft; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption; renderType: Theme.textCrisp }
                                        }
                                        NyxIcon { visible: row.m.muted; name: "sound"; size: 12; color: Theme.swaTextLabel; opacity: 0.7 }
                                        SetGlyph { mx: Theme.mx; visible: !!row.m.answered; name: "undo"; size: 12; color: Theme.swaTextLabel }
                                        NyxIcon { visible: !!row.m.attach; name: "clip"; size: 12; color: Theme.swaTextSoft }
                                        Rectangle { visible: row.m.fcol >= 0; width: 8; height: 8; radius: 2; rotation: 45; color: row.m.fcol >= 0 ? win.flagTones[row.m.fcol] : "transparent" }
                                        Text { textFormat: Text.PlainText; text: win.when(row.m.date); color: row.unread ? Theme.swaAccInk : Theme.swaTextLabel; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption; renderType: Theme.textCrisp }
                                    }
                                    RowLayout {
                                        visible: win.density !== "compact"
                                        Layout.fillWidth: true
                                        spacing: Theme.s1
                                        Text { textFormat: Text.PlainText;
                                            Layout.fillWidth: true
                                            text: row.m.subject || qsTr("(no subject)")
                                            color: row.unread ? Theme.swaTextValue : Theme.swaTextSoft
                                            font.family: Theme.fUi
                                            font.pixelSize: Theme.tLabel
                                            font.weight: row.unread ? Font.Medium : Font.Normal
                                            elide: Text.ElideRight
                                            renderType: Theme.textCrisp
                                        }
                                        Repeater {
                                            model: (row.m.labels || []).slice(0, 2)
                                            delegate: Chip { required property string modelData; text: modelData; tint: Theme.swaVioletFill; implicitHeight: 16 }
                                        }
                                        NyxIcon {
                                            name: "star"; size: 14
                                            color: row.m.flagged ? Theme.swaWeave : Theme.swaTextLabel
                                            opacity: row.m.flagged || rowHov.hovered ? 1 : 0
                                            visible: row.m.folder.charAt(0) !== "@" || !!row.m.flagged
                                            TapHandler { onTapped: win.flag([row.m], "flagged", !row.m.flagged, true) }
                                        }
                                    }
                                    Text { textFormat: Text.PlainText;
                                        visible: win.pl > 0
                                        Layout.fillWidth: true
                                        Layout.preferredHeight: win.pl * (win.density === "roomy" ? 17 : win.density === "compact" ? 15 : 16)
                                        text: row.m.snippet || " "
                                        color: Theme.swaTextLabel
                                        font.family: Theme.fUi
                                        font.pixelSize: Theme.tCaption + 1
                                        wrapMode: Text.Wrap
                                        elide: Text.ElideRight
                                        maximumLineCount: win.pl
                                        renderType: Theme.textCrisp
                                    }
                                }
                                HoverHandler { id: rowHov; onHoveredChanged: if (hovered) row.lit = true }
                                DragHandler {
                                    id: rowDrag
                                    target: null
                                    enabled: row.m.folder.charAt(0) !== "@"
                                    onActiveChanged: {
                                        if (active) {
                                            ghost.rows = win.sel[row.k] && win.selRows.length > 1 ? win.selRows : [row.m];
                                            ghost.Drag.active = true;
                                        } else { ghost.Drag.drop(); ghost.Drag.active = false; }
                                    }
                                    onCentroidChanged: if (active) { var p = ghost.parent.mapFromItem(null, centroid.scenePosition.x, centroid.scenePosition.y); ghost.x = p.x + 8; ghost.y = p.y - ghost.height / 2; }
                                }
                                TapHandler { id: rowTap; acceptedButtons: Qt.LeftButton; onTapped: function (ep) { win.keyNav = false; win.selectAt(row.index, ep.modifiers); win.takeKeys(); } onDoubleTapped: { if (row.m.folder === "@drafts") win.editDraft(row.m.draftId); else { win.readOpen = true; } } }
                                TapHandler {
                                    acceptedButtons: Qt.RightButton
                                    onTapped: function (ep) {         // the menu knows its letter: what is open and chosen stays (T-0269)
                                        var g = row.mapToItem(null, ep.position.x, ep.position.y);
                                        Menu.openAtPointer(win.msgMenu(row.m), null, row.m.subject || "", win.x + g.x, win.y + g.y);
                                    }
                                }
                            }
                            ScrollRail { flick: list; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom }
                            // empty / loading states
                            ColumnLayout {
                                anchors.centerIn: parent
                                width: parent.width - Theme.s6 * 2
                                visible: !win.shown.length
                                spacing: Theme.s4
                                // the centerpiece of an empty list (t0102): its glyph on a pool of velvet plum; an Inbox with nothing
                                // waiting wears the check
                                Emblem {
                                    id: listEmblem
                                    Layout.alignment: Qt.AlignHCenter
                                    readonly property bool zero: !win.syncing && !win.listLost && !win.query.length && win.filter === "all" && win.folderUse === "inbox"
                                    size: 64
                                    icon: win.syncing ? "refresh" : win.query.length ? "search" : win.folder === "@vip" ? "heart" : win.folder === "@snoozed" ? "clock" : win.folder === "@followups" ? "bell" : listEmblem.zero ? "check" : win.folderGlyph(win.folderUse)
                                }
                                Text { textFormat: Text.PlainText;
                                    Layout.fillWidth: true
                                    horizontalAlignment: Text.AlignHCenter
                                    wrapMode: Text.WordWrap
                                    color: Theme.swaTextSoft
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tBody
                                    renderType: Theme.textCrisp
                                    text: win.syncing && !win.msgs.length ? qsTr("Getting your mail…")
                                        : win.listLost && !win.msgs.length ? qsTr("The copy of this folder on this computer can't be read. It comes back as soon as the mail server answers.")
                                        : win.query.length ? qsTr("Nothing here matches. Press Enter to ask the server, or add in:anywhere to look everywhere.")
                                        : win.filter === "unread" ? qsTr("No unread mail. Nice.")
                                        : win.filter === "starred" ? qsTr("Nothing starred or flagged here.")
                                        : win.filter === "files" ? qsTr("No messages with attachments.")
                                        : win.folder === "@drafts" ? win.badLetters(win.draftsBad) || qsTr("No unsent drafts.")
                                        : win.folder === "@vip" ? (win.vip.length ? qsTr("Nothing from your VIPs saved on this computer yet.") : qsTr("Right-click a message ▸ Add to VIPs."))
                                        : win.folder === "@flagged" ? qsTr("Star or flag a message and it shows up here, from every account.")
                                        : win.folder === "@snoozed" ? win.listBad("marks") || win.marksBad || qsTr("Nothing is snoozed.")
                                        : win.folder === "@scheduled" ? win.badLetters(win.outboxBad) || qsTr("Nothing waiting to be sent.")
                                        : win.folder === "@followups" ? win.listBad("marks") || win.marksBad || qsTr("No reminders.")
                                        : win.folderUse === "trash" ? qsTr("Trash is empty.")
                                        : win.folderUse === "junk" ? qsTr("No junk mail.")
                                        : win.folderUse === "inbox" ? qsTr("Inbox zero. Nothing waiting.")
                                        : qsTr("No messages in %1.").arg(win.folderLabel)
                                }
                                Tool { Layout.alignment: Qt.AlignHCenter; visible: !win.syncing && !win.query.length && !win.virtualFolder; icon: "refresh"; mark: qsTr("Check for new mail"); onTapped: win.checkAll() }
                            }
                        }
                        Label { renderType: Theme.textCrisp; Layout.fillWidth: true; visible: win.selRows.length > 1; text: qsTr("%1 selected — drag them onto a folder, or use the toolbar").arg(win.selRows.length); color: Theme.swaAccInk }
                    }
                }

                // ── the reading pane ──
                RoseFace {
                    plain: true; asWell: true; roseRadius: Theme.rPlate; poolA: 0.22
                    id: readBox
                    visible: win.prefs.pane !== "off" || win.readOpen || win.fileOpen
                    Layout.fillWidth: true
                    Layout.topMargin: listBox.visible && win.prefs.pane === "right" && listFrame.on ? listFrame.lineY : 0          // the two lines run level
                    Layout.fillHeight: true
                    radius: Theme.r2
                    color: Theme.swaSurface
                    border.width: Theme.hair
                    border.color: Theme.swaSeamInk
                    clip: true
                    readonly property var sched: win.curMsg && win.curMsg.sched ? win.curMsg.sched : null
                    readonly property var rem: win.curMsg && win.curMsg.rem && !win.curMsg.uid ? win.curMsg.rem : null
                    BoardFrame { anchors.fill: parent; pool: false }          // T-0218: the letter's own frame

                    // the stage with nothing on it (t0102): never dead space. The folder's name stands where a subject would, with
                    // the plum hairline under it, what is waiting in it, and the three things most often done from here.
                    ColumnLayout {
                        id: welcome
                        anchors.fill: parent
                        anchors.margins: Theme.s6
                        visible: ((!win.body && !win.bodyLoading) || win.selRows.length > 1) && !readBox.sched && !readBox.rem
                        spacing: Theme.s4
                        readonly property bool calm: !win.bodyError.length && win.selRows.length < 2      // nothing chosen and nothing wrong
                        MailStage { visible: welcome.calm; Layout.fillWidth: true; Layout.fillHeight: true; app: win; title: win.serverResults ? qsTr("Search results") : win.folderLabel; unread: win.unreadHere; note: win.weekNote }
                        // several chosen, or a message that did not open
                        Item { visible: !welcome.calm; Layout.fillHeight: true }
                        Emblem {
                            visible: !welcome.calm
                            Layout.alignment: Qt.AlignHCenter
                            size: 84
                            icon: win.bodyError.length ? "warn" : "layers"
                            ink: win.bodyError.length ? Theme.swaWarnMi : Theme.swaTextValue
                        }
                        Text { textFormat: Text.PlainText;
                            Layout.fillWidth: true
                            visible: !welcome.calm
                            horizontalAlignment: Text.AlignHCenter
                            wrapMode: Text.WordWrap
                            text: win.selRows.length > 1 ? qsTr("%1 messages selected").arg(win.selRows.length) : win.bodyError
                            color: Theme.swaTextValue
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tHead
                            renderType: Theme.textCrisp
                        }
                        Tool { Layout.alignment: Qt.AlignHCenter; visible: win.bodyError.length > 0 && !!win.curMsg; mark: qsTr("Try again"); onTapped: win.loadBody(win.curMsg) }
                        Item { visible: !welcome.calm; Layout.fillHeight: true }
                        // the foot of the stage: what to do from here
                        RowLayout {
                            Layout.fillWidth: true
                            visible: welcome.calm
                            spacing: Theme.s2
                            Tool { icon: "pen"; mark: qsTr("New message"); onTapped: win.compose(null) }
                            Tool { icon: "refresh"; on: win.syncing; mark: qsTr("Check for new mail"); onTapped: win.checkAll() }
                            Tool { visible: welcome.width >= 350; icon: "kb"; tip: qsTr("Keyboard shortcuts"); onTapped: win.openSheet("keys") }
                            Label { Layout.fillWidth: true; Layout.leftMargin: Theme.s4; horizontalAlignment: Text.AlignRight; visible: readBox.width >= 520; color: Theme.swaTextLabel; text: qsTr("Pick a message to read it here.") }
                        }
                        Text { textFormat: Text.PlainText;
                            Layout.fillWidth: true
                            visible: !win.bodyError.length && !win.selRows.length && readBox.width >= 520 && readBox.height >= 420
                            text: qsTr("↑ ↓ move · R reply · E archive · B snooze · Del delete · ? all shortcuts")
                            color: Theme.swaTextLabel
                            font.family: Theme.fUi
                            font.pixelSize: Theme.tCaption
                            elide: Text.ElideRight
                            renderType: Theme.textCrisp
                        }
                    }
                    // a scheduled message: when, and what can change
                    ColumnLayout {
                        visible: !!readBox.sched
                        anchors.fill: parent
                        anchors.margins: Theme.s6
                        spacing: Theme.s3
                        Text { textFormat: Text.PlainText; Layout.fillWidth: true; text: readBox.sched ? (readBox.sched.subject || qsTr("(no subject)")) : ""; wrapMode: Text.WordWrap; color: Theme.swaTextValue; font.family: Theme.fUiTitle; font.pixelSize: Theme.typePx(26); font.weight: Theme.swaHeroW(Font.Medium); renderType: Theme.textCrisp }
                        Label { renderType: Theme.textCrisp; Layout.fillWidth: true; textFormat: Text.PlainText; text: readBox.sched ? qsTr("To %1 · goes %2").arg(readBox.sched.to).arg(win.whenWords(readBox.sched.sendAt * 1000)) : "" ; color: Theme.swaAccInk }
                        Label { renderType: Theme.textCrisp; Layout.fillWidth: true; visible: !!readBox.sched && (!!readBox.sched.error || !!readBox.sched.unsure); wrapMode: Text.WordWrap; color: Theme.swaWarnMi; text: readBox.sched && readBox.sched.unsure ? qsTr("Nobody knows whether this went out: the connection ended before the server confirmed it. Look in Sent. Mail does not send it again by itself.") : readBox.sched && readBox.sched.error ? qsTr("Last try: %1 Mail keeps trying.").arg(readBox.sched.error) : "" }
                        RowLayout {
                            spacing: Theme.s2
                            Tool { icon: "next"; mark: qsTr("Send now"); onTapped: win.sendScheduledNow(readBox.sched) }
                            Tool { icon: "clock"; mark: qsTr("Change the time"); onTapped: win.reschedule(readBox.sched) }
                            Tool { icon: "pen"; mark: qsTr("Edit"); onTapped: win.unschedule(readBox.sched, true) }
                            Tool { icon: "x"; mark: qsTr("Don't send"); onTapped: win.unschedule(readBox.sched, false) }
                        }
                        Text { textFormat: Text.PlainText; Layout.fillWidth: true; Layout.fillHeight: true; text: readBox.sched ? (readBox.sched.text || "") : ""; wrapMode: Text.Wrap; color: Theme.swaTextSoft; font.family: Theme.fUi; font.pixelSize: Theme.tBody; elide: Text.ElideRight; renderType: Theme.textCrisp }
                    }
                    // a follow-up on something sent
                    ColumnLayout {
                        visible: !!readBox.rem
                        anchors.centerIn: parent
                        width: parent.width - Theme.s8 * 2
                        spacing: Theme.s3
                        NyxIcon { Layout.alignment: Qt.AlignHCenter; name: "bell"; size: 36; color: Theme.swaAccInk }
                        Text { textFormat: Text.PlainText; Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap; text: readBox.rem ? qsTr("“%1” to %2").arg(readBox.rem.subject).arg(readBox.rem.to || "") : ""; color: Theme.swaTextValue; font.family: Theme.fUi; font.pixelSize: Theme.tBody; renderType: Theme.textCrisp }
                        Label { renderType: Theme.textCrisp; Layout.fillWidth: true; horizontalAlignment: Text.AlignHCenter; wrapMode: Text.WordWrap; text: readBox.rem ? qsTr("Mail reminds you %1 if nobody has answered by then, and lets it go by itself when someone does.").arg(win.whenWords(readBox.rem.until * 1000)) : "" }
                        Tool { Layout.alignment: Qt.AlignHCenter; icon: "check"; mark: qsTr("Remove the reminder"); onTapped: win.dropReminder(readBox.rem) }
                    }
                    Text { textFormat: Text.PlainText;
                        anchors.centerIn: parent
                        visible: win.bodyLoading
                        text: qsTr("Opening…")
                        color: Theme.swaTextSoft
                        font.family: Theme.fUi
                        font.pixelSize: Theme.tBody
                        renderType: Theme.textCrisp
                    }

                    Flickable {
                        id: readFlick
                        visible: !!win.body && !win.bodyLoading && win.selRows.length < 2 && !readBox.sched
                        anchors.fill: parent
                        anchors.margins: Theme.s6
                        anchors.rightMargin: sideBox.visible ? sideBox.width + Theme.s6 * 2 + Theme.s4 : Theme.s6
                        contentHeight: readCol.height
                        boundsBehavior: Flickable.StopAtBounds
                        clip: true
                        ColumnLayout {
                            id: readCol
                            readonly property bool tight: readCol.width < 420       // the smallest window: signs instead of words
                            width: readFlick.width
                            height: Math.max(readCol.implicitHeight, readFlick.height)
                            spacing: Theme.s3
                            RowLayout {
                                Layout.fillWidth: true
                                visible: win.prefs.pane === "off" || (!!win.body && win.body.acct === "@file")
                                Tool { visible: win.prefs.pane === "off" && !win.fileOpen; icon: "prev"; mark: qsTr("Back to the list"); keys: "Esc"; onTapped: win.readOpen = false }
                                Tool { visible: win.fileOpen; icon: "prev"; mark: qsTr("Back"); keys: "Esc"; onTapped: win.closeFile() }
                                Chip { visible: !!win.body && win.body.acct === "@file"; text: qsTr("Opened from a file"); tint: Theme.swaWeave }
                                Item { Layout.fillWidth: true }
                            }
                            Text { textFormat: Text.PlainText;
                                Layout.fillWidth: true
                                text: win.body ? (win.body.subject || qsTr("(no subject)")) : ""
                                wrapMode: Text.Wrap
                                color: Theme.swaTextValue
                                font.family: Theme.fUiTitle
                                font.pixelSize: Theme.typePx(26)
                                font.weight: Theme.swaHeroW(Font.Medium)
                                renderType: Theme.textCrisp
                            }
                            // the hairline under the subject (t0102): velvet plum where it starts, the label light in the middle, gone
                            // before the line ends. It runs out from the left once for each message opened, so the eye lands on the
                            // subject that just changed; under Reduce motion it simply stands there.
                            Item {
                                id: subjRule
                                Layout.fillWidth: true
                                Layout.preferredHeight: 2
                                property real run: 1
                                Rectangle {
                                    width: Math.round(Math.min(subjRule.width, Theme.px(420)) * subjRule.run); height: 2; radius: 1
                                    gradient: Gradient { orientation: Gradient.Horizontal
                                        GradientStop { position: 0; color: Theme.calTodayPool }
                                        GradientStop { position: 0.5; color: Theme.mxBleed ? Theme.wineGraph : Theme.swaTextLabel }
                                        GradientStop { position: 1; color: Theme.soften(Theme.calTodayPool, 0) } }
                                }
                                NumberAnimation { id: subjRun; target: subjRule; property: "run"; from: 0.1; to: 1; duration: Theme.durSettle; easing.type: Easing.OutCubic }
                                Connections { target: win; function onBodyChanged() { if (win.body && !Theme.stillMotion) subjRun.restart(); } }
                            }
                            Flow {
                                Layout.fillWidth: true
                                visible: !!win.curMsg && ((win.curMsg.labels || []).length > 0 || win.curMsg.fcol >= 0 || win.curMsg.muted)
                                spacing: Theme.s2
                                Repeater { model: win.curMsg ? (win.curMsg.labels || []) : []; delegate: Chip { required property string modelData; text: modelData; tint: Theme.swaVioletFill } }
                                Chip { visible: !!win.curMsg && win.curMsg.fcol >= 0; text: win.curMsg && win.curMsg.fcol >= 0 ? qsTr("Flagged %1").arg(win.flagName(win.curMsg.fcol)) : ""; tint: win.curMsg && win.curMsg.fcol >= 0 ? win.flagTones[win.curMsg.fcol] : Theme.swaAccent; closable: true; onClosed: win.colourFlag([win.curMsg], -1) }
                                Chip { visible: !!win.curMsg && win.curMsg.muted; text: qsTr("Muted"); tint: Theme.swaTextLabel; closable: true; onClosed: win.toggleMute([win.curMsg]) }
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: Theme.s3
                                Crest {
                                    name: win.body && win.body.from ? win.body.from.name : ""; email: win.body && win.body.from ? win.body.from.email : ""
                                    vip: !!win.body && !!win.body.from && !!win.vipSet[String(win.body.from.email).toLowerCase()]
                                    Layout.leftMargin: vip ? Theme.s2 : 0      // its ring stands outside of it
                                }
                                ColumnLayout {
                                    Layout.fillWidth: true
                                    spacing: 2
                                    RowLayout {
                                        Layout.fillWidth: true
                                        Text { textFormat: Text.PlainText; Layout.maximumWidth: Theme.px(readCol.width * 0.45); text: win.body ? win.who(win.body.from) : ""; elide: Text.ElideRight; color: Theme.swaTextValue; font.family: Theme.fUi; font.pixelSize: Theme.tBody; font.weight: Font.DemiBold; renderType: Theme.textCrisp }
                                        NyxIcon { visible: !!win.body && !!win.body.from && !!win.vipSet[String(win.body.from.email).toLowerCase()]; name: "heart"; size: 12; color: Theme.swaWeave }
                                        Label { renderType: Theme.textCrisp; Layout.fillWidth: true; textFormat: Text.PlainText; text: win.body && win.body.from ? "<" + win.body.from.email + ">" : "" }
                                        Label { renderType: Theme.textCrisp; textFormat: Text.PlainText; text: win.body ? win.fmtStamp(win.body.date || (win.curMsg ? win.curMsg.date : 0), ("ddd d MMM yyyy, " + Prefs.timeFmt)) : "" }
                                    }
                                    Label { renderType: Theme.textCrisp; Layout.fillWidth: true; textFormat: Text.PlainText; text: win.body ? qsTr("To: %1").arg(win.whoList(win.body.to)) + (win.body.cc.length ? "   " + qsTr("Cc: %1").arg(win.whoList(win.body.cc)) : "") : "" }
                                }
                            }
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: Theme.s2
                                Tool { icon: "undo"; mark: qsTr("Reply"); onTapped: win.reply(false) }
                                Tool { icon: "layers"; mark: readCol.tight ? "" : qsTr("Reply all"); tip: readCol.tight ? qsTr("Reply all") : ""; visible: !!win.body && (win.body.to.length + win.body.cc.length) > 1; onTapped: win.reply(true) }
                                Tool { icon: "redo"; mark: readCol.tight ? "" : qsTr("Forward"); tip: readCol.tight ? qsTr("Forward") : ""; onTapped: win.forward() }
                                Tool { id: rSnz; icon: "clock"; tip: qsTr("Snooze"); visible: !!win.curMsg && win.targets.length > 0; onTapped: win.menuAt(rSnz, qsTr("Snooze until"), win.snoozeMenu(win.targets)) }
                                Tool { id: rRem; icon: "bell"; tip: qsTr("Remind me"); visible: !!win.curMsg && win.targets.length > 0; onTapped: win.menuAt(rRem, qsTr("Remind me"), win.remindMenu(win.targets)) }
                                Tool { id: rMore; icon: "more"; tip: qsTr("More"); visible: !!win.curMsg; onTapped: win.menuAt(rMore, win.curMsg.subject, win.msgMenu(win.curMsg)) }
                                Item { Layout.fillWidth: true }
                                AppSeg {
                                    visible: !!win.body && win.body.hasHtml && readCol.width >= 560
                                    small: true
                                    options: [{ value: false, label: qsTr("Reader") }, { value: true, label: qsTr("Original") }]
                                    value: win.original
                                    onSelected: function (v) { win.original = v; }
                                }
                            }
                            AppSeg {          // a row of its own where the buttons need theirs
                                visible: !!win.body && win.body.hasHtml && readCol.width < 560
                                small: true
                                options: [{ value: false, label: qsTr("Reader") }, { value: true, label: qsTr("Original") }]
                                value: win.original
                                onSelected: function (v) { win.original = v; }
                            }
                            // pictures blocked
                            RoseFace { bare: Theme.mxBleed; SwaPlate {}
                                plain: true; still: true; spillA: 0
                                visible: !!win.body && win.body.blocked > 0 && !win.showRemote
                                Layout.fillWidth: true
                                Layout.preferredHeight: 40
                                radius: Theme.r1
                                color: Theme.swaSheetInk
                                border.width: Theme.hair
                                border.color: Theme.swaSeamInk
                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: Theme.s3
                                    anchors.rightMargin: Theme.s2
                                    NyxIcon { name: "shield"; size: 16; color: Theme.swaAccInk }
                                    Label { renderType: Theme.textCrisp; Layout.fillWidth: true; wrapMode: Text.WordWrap; maximumLineCount: 2; color: Theme.swaTextValue; textFormat: Text.PlainText; text: win.body ? (win.body.blocked === 1 ? qsTr("1 picture from the internet was blocked so the sender can't see you opened this.") : qsTr("%1 pictures from the internet were blocked so the sender can't see you opened this.").arg(win.body.blocked)) : "" }
                                    Tool { mark: qsTr("Show pictures"); onTapped: { win.showRemote = true; if (win.curMsg) win.loadBody(win.curMsg); } }
                                }
                            }
                            // a mailing list
                            RoseFace { bare: Theme.mxBleed; SwaPlate {}
                                plain: true; still: true; spillA: 0
                                visible: !!win.body && !!win.body.unsub && win.body.unsub.how.length > 0
                                Layout.fillWidth: true
                                Layout.preferredHeight: 40
                                radius: Theme.r1
                                color: Theme.swaSheetInk
                                border.width: Theme.hair
                                border.color: Theme.swaSeamInk
                                RowLayout {
                                    anchors.fill: parent
                                    anchors.leftMargin: Theme.s3
                                    anchors.rightMargin: Theme.s2
                                    NyxIcon { name: "list"; size: 16; color: Theme.swaTextSoft }
                                    Label { renderType: Theme.textCrisp; Layout.fillWidth: true; wrapMode: Text.WordWrap; maximumLineCount: 2; color: Theme.swaTextValue; textFormat: Text.PlainText; text: win.body ? qsTr("From the mailing list %1").arg(win.body.listName || win.who(win.body.from)) : "" }
                                    Tool { icon: "x"; mark: qsTr("Unsubscribe"); onTapped: win.showUnsub() }
                                }
                            }
                            // the message itself
                            Rectangle {
                                Layout.fillWidth: true
                                Layout.preferredHeight: bodyText.implicitHeight + (win.original ? Theme.s6 * 2 : 0)
                                radius: Theme.r2
                                color: win.original ? Paper.paper.bg : "transparent"
                                TextEdit {
                                    id: bodyText
                                    x: win.original ? Theme.s6 : 0
                                    y: win.original ? Theme.s6 : 0
                                    width: parent.width - (win.original ? Theme.s6 * 2 : 0)
                                    readOnly: true
                                    selectByMouse: true
                                    textFormat: TextEdit.RichText
                                    wrapMode: TextEdit.Wrap
                                    text: !win.body ? "" : win.original && win.body.original ? win.body.original : "<style>a { color: " + String(Theme.swaTextValue) + "; }</style>" + String(win.body.html).replace(/@@QUOTE@@/g, String(Theme.swaTextSoft))   // plaintext-ok: mail-io rebuilds the body from an allow-list, remote pictures blocked (Q-039a D1)
                                    color: win.original ? Paper.paper.ink : Theme.swaTextValue
                                    selectionColor: Theme.soften(Theme.swaAccFill, 0.35)
                                    font.family: Theme.fUi
                                    font.pixelSize: Theme.tBody + 1
                                    renderType: Theme.textCrisp
                                    onLinkHovered: function (l) { win.hoverLink = l; }
                                    onLinkActivated: function (l) { win.openLink(l); }
                                    HoverHandler { cursorShape: bodyText.hoveredLink.length ? Qt.PointingHandCursor : Qt.IBeamCursor }
                                }
                            }
                            // attachments
                            AppCap { ruled: true; Layout.fillWidth: true; visible: !!win.body && win.body.attachments.length > 0; label: win.body ? (win.body.attachments.length === 1 ? qsTr("1 attachment") : qsTr("%1 attachments").arg(win.body.attachments.length)) : "" }
                            Flow {
                                Layout.fillWidth: true
                                visible: !!win.body && win.body.attachments.length > 0
                                spacing: Theme.s2
                                Repeater {
                                    model: win.body ? win.body.attachments : []
                                    delegate: RoseFace { bare: Theme.mxBleed; SwaPlate {}
                                        plain: true; pressed: attMouse.pressed; hot: chipHov.hovered; edgeInk: chip.modelData.risky ? Theme.swaWarnMi : "transparent"
                                        id: chip
                                        required property var modelData
                                        readonly property string staged: win.attPath(chip.modelData)
                                        // T-0264: a picture shows itself over its name (from the same private copy a drag uses)
                                        readonly property bool pic: !chip.modelData.risky && /^image\/(png|jpe?g|webp)$/.test(chip.modelData.type || "") && chip.modelData.size < 8 * 1048576
                                        readonly property bool shows: chip.pic && chip.staged.length > 0 && thumb.status === Image.Ready
                                        Component.onCompleted: if (chip.pic) win.stageAttachment(chip.modelData)
                                        width: chip.shows ? 260 : Math.min(300, chipRow.implicitWidth + Theme.s3 * 2)
                                        height: chip.shows ? 46 + 146 : 46
                                        radius: Theme.r1
                                        color: chipHov.hovered ? Theme.soften(Theme.swaAccFill, Theme.aFaint) : Theme.swaElevated
                                        border.width: Theme.hair
                                        border.color: chip.modelData.risky ? Theme.swaWarnMi : chipHov.hovered ? Theme.swaLitLook[4] : Theme.swaSeamInk
                                        // crisp (t0102): Tab reaches a chip and Enter opens it, the ring says where the keys are
                                        readonly property string kind: win.fileKind(chip.modelData.name)
                                        activeFocusOnTab: true
                                        Accessible.role: Accessible.Button
                                        Accessible.name: chip.modelData.name
                                        Accessible.onPressAction: win.openAttachment(chip.modelData, false)
                                        Keys.onReturnPressed: win.openAttachment(chip.modelData, false)
                                        Keys.onEnterPressed: win.openAttachment(chip.modelData, false)
                                        FocusRing { anchors.fill: parent; radius: Theme.r1; active: chip.activeFocus }
                                        Image {
                                            id: thumb
                                            visible: chip.shows
                                            x: Theme.s2; y: Theme.s2; width: parent.width - 2 * x; height: 146 - y
                                            fillMode: Image.PreserveAspectCrop; asynchronous: true; cache: false
                                            sourceSize.width: 520
                                            source: chip.pic && chip.staged.length ? "file://" + chip.staged.split("/").map(encodeURIComponent).join("/") : ""
                                        }
                                        RowLayout {
                                            id: chipRow
                                            anchors.left: parent.left; anchors.right: parent.right; anchors.bottom: parent.bottom
                                            height: 46
                                            anchors.leftMargin: Theme.s3
                                            anchors.rightMargin: Theme.s2
                                            spacing: Theme.s2
                                            // the glyph on its own pool of plum, which lifts under the hand; a risky file keeps the warning tone
                                            Item {
                                                implicitWidth: 30; implicitHeight: 30
                                                PlumPool { anchors.fill: parent; visible: !chip.modelData.risky; lift: chipHov.hovered || chip.activeFocus ? 1 : 0 }
                                                // T-0171: the file wears the picture of its kind, as in Files; a risky one keeps the warning
                                                LookIcons.Art { id: chipArt; visible: chipArt.drawn; anchors.centerIn: parent; size: 22; source: chip.modelData.risky ? "" : LookIcons.fileArt(String(chip.modelData.name || ""), false) }
                                                NyxIcon { visible: !chipArt.drawn; anchors.centerIn: parent; name: chip.modelData.risky ? "warn" : /^image\//.test(chip.modelData.type) ? "img" : /pdf|text/.test(chip.modelData.type) ? "note" : "clip"; size: 16; color: chip.modelData.risky ? Theme.swaWarnMi : Theme.swaAccInk }
                                            }
                                            ColumnLayout {
                                                spacing: 0
                                                Text { textFormat: Text.PlainText; Layout.maximumWidth: 150; text: chip.modelData.name; elide: Text.ElideMiddle; color: Theme.swaTextValue; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; font.weight: Font.Medium; renderType: Theme.textCrisp }
                                                Label { renderType: Theme.textCrisp; textFormat: Text.PlainText; font.family: Theme.swaNum; font.features: Theme.swaTnum; text: (chip.kind.length ? chip.kind + "  ·  " : "") + win.fmtSize(chip.modelData.size) + (chip.modelData.risky ? "  ·  " + qsTr("can run programs") : "") }
                                            }
                                            Tool { icon: "eye"; tip: qsTr("Open"); onTapped: win.openAttachment(chip.modelData, false) }
                                            Tool { icon: "dl"; tip: qsTr("Save…"); onTapped: win.openAttachment(chip.modelData, true) }
                                        }
                                        HoverHandler { id: chipHov; onHoveredChanged: if (hovered) win.stageAttachment(chip.modelData) }
                                        // drag out to Files or the desktop: a private copy, ready once the pointer was over it
                                        Item {
                                            id: attDrag
                                            width: 1; height: 1
                                            Drag.dragType: Drag.Automatic
                                            Drag.supportedActions: Qt.CopyAction
                                            Drag.proposedAction: Qt.CopyAction
                                            Drag.active: attMouse.drag.active && chip.staged.length > 0
                                            Drag.mimeData: ({ "text/uri-list": "file://" + encodeURI(chip.staged) + "\r\n" })
                                            Drag.onDragFinished: function (act) { attDrag.x = 0; attDrag.y = 0; if (act !== Qt.IgnoreAction) win.say(qsTr("Copied “%1”").arg(chip.modelData.name)); }
                                        }
                                        MouseArea {
                                            id: attMouse
                                            anchors.fill: parent
                                            anchors.rightMargin: 72
                                            drag.target: attDrag
                                            onPressed: win.stageAttachment(chip.modelData)
                                            onDoubleClicked: win.openAttachment(chip.modelData, false)
                                        }
                                    }
                                }
                                Tool { visible: !!win.body && win.body.attachments.length > 1; icon: "dl"; mark: qsTr("Save all"); onTapped: win.saveAllAttachments() }
                            }
                            // quick replies
                            Flow {
                                Layout.fillWidth: true
                                visible: !!win.body && win.body.acct !== "@file" && (win.prefs.quickReplies || []).length > 0
                                spacing: Theme.s2
                                Repeater {
                                    model: win.prefs.quickReplies || []
                                    delegate: Tool { required property string modelData; icon: "undo"; mark: modelData; tip: qsTr("Reply with this (you can still change it)"); onTapped: win.quickReply(modelData) }
                                }
                            }
                            // the rest of the conversation
                            AppCap { ruled: true; Layout.fillWidth: true; visible: win.threadOf(win.curMsg).length > 1; label: qsTr("In this conversation") }
                            Repeater {
                                model: win.threadOf(win.curMsg).length > 1 ? win.threadOf(win.curMsg) : []
                                delegate: AppRow {
                                    id: tr
                                    required property var modelData
                                    Layout.fillWidth: true
                                    icon: win.body && tr.modelData.uid === win.body.uid ? "eye" : tr.modelData.seen ? "mail" : "bell"
                                    title: win.who(tr.modelData.from) + " — " + win.when(tr.modelData.date)
                                    sub: tr.modelData.snippet || tr.modelData.subject
                                    selected: !!win.body && tr.modelData.uid === win.body.uid
                                    onTapped: win.openMsg(tr.modelData)
                                }
                            }
                            // and what a short letter leaves free: who wrote it, and what is still unread
                            MailSender {
                                visible: !readBox.roomy && win.fromEmail.length > 0
                                Layout.fillWidth: true
                                Layout.fillHeight: true
                                Layout.topMargin: Theme.s4
                                app: win; who: win.body ? win.body.from : null; rows: win.fromHere.rows; ready: win.fromHere.ready
                            }
                            MailNext { visible: readBox.roomy && win.fromEmail.length > 0; Layout.fillWidth: true; Layout.fillHeight: true; Layout.topMargin: Theme.s5; app: win }
                            Item { visible: !win.fromEmail.length; Layout.fillHeight: true }
                        }
                    }
                    // T-0264: in a wide window the writer stands beside the letter, the whole height of it
                    readonly property bool roomy: readBox.width >= 860
                    MailSender {
                        id: sideBox
                        visible: readFlick.visible && readBox.roomy && win.fromEmail.length > 0
                        side: true
                        anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom
                        anchors.margins: Theme.s6
                        width: Theme.px(Math.max(300, Math.min(400, readBox.width * 0.32)))
                        app: win; who: win.body ? win.body.from : null; rows: win.fromHere.rows; ready: win.fromHere.ready
                    }
                    Rectangle { visible: sideBox.visible; x: sideBox.x - Theme.s6; anchors.top: sideBox.top; anchors.bottom: sideBox.bottom; width: Theme.hair; color: Theme.soften(Theme.wineLine, Theme.boardLineA) }
                    ScrollRail { flick: readFlick; anchors.right: sideBox.visible ? sideBox.left : parent.right; anchors.rightMargin: sideBox.visible ? Theme.s6 : 0; anchors.top: parent.top; anchors.bottom: parent.bottom; visible: readFlick.visible }
                }
            }

            // ── no account yet: the welcome ──
            MailWelcome {
                visible: win.accounts.length === 0 && !win.fileOpen
                Layout.fillWidth: true
                Layout.fillHeight: true
                app: win
                onProvider: function (pid) { win.openSheet("setup"); win.setupPart().found = null; win.setupPart().usePreset(pid); }
            }
        }

        // ── the status line ──
        RowLayout {
            Layout.fillWidth: true
            Layout.preferredHeight: 22
            spacing: Theme.s3
            NyxIcon { visible: win.hoverLink.length > 0; name: "globe"; size: 12; color: Theme.swaAccInk }
            Text { textFormat: Text.PlainText;
                Layout.fillWidth: true
                text: win.hoverLink.length ? qsTr("Opens %1").arg(win.hoverLink) + (win.body && win.body.deceptive && win.body.deceptive[win.hoverLink] ? "  —  " + qsTr("not the site the text names") : "")
                    : win.notice.length ? win.notice : win.curAcct ? (win.msgs.length === 1 ? qsTr("1 message · %1") : qsTr("%1 messages · %2").arg(win.msgs.length)).arg(win.curAcct.email) : ""
                color: win.hoverLink.length ? (win.body && win.body.deceptive && win.body.deceptive[win.hoverLink] ? Theme.swaWarnMi : Theme.swaAccInk) : win.notice.length ? Theme.swaTextValue : Theme.swaTextLabel
                elide: Text.ElideMiddle
                font.family: win.hoverLink.length ? Theme.swaNum : Theme.fUi; font.features: Theme.swaTnum
                font.pixelSize: Theme.tLabel
                renderType: Theme.textCrisp
            }
            Label { renderType: Theme.textCrisp; visible: win.pushOn && win.accounts.length > 0; text: { var on = 0, off = 0; for (var k in win.conn) { if (win.conn[k].state === "online") on++; else if (win.conn[k].state === "offline") off++; } return off ? qsTr("%1 offline — retrying").arg(off) : on ? qsTr("Push on") : qsTr("Connecting…"); } color: Theme.swaTextLabel }
        }
    }

    // the chip that follows the pointer while messages are dragged onto a folder
    Rectangle { property color swaInk: Theme.swaSheetInk; SwaPool { sheet: true }
        id: ghost
        property var rows: []
        visible: ghost.Drag.active
        z: 99
        width: Math.min(280, ghostText.implicitWidth + Theme.s4 * 2 + 20)
        height: 34
        radius: Theme.r1
        color: Theme.mxBleed ? "transparent" : Theme.swaSheetInk
        border.width: Theme.hair
        border.color: Theme.mxBleed ? "transparent" : Theme.swaLitLook[4]
        Drag.keys: ["nyxus-mail-msg"]
        Drag.hotSpot.x: 0
        Drag.hotSpot.y: ghost.height / 2
        RowLayout {
            anchors.centerIn: parent
            spacing: Theme.s2
            NyxIcon { name: "mail"; size: 14; color: Theme.swaAccInk }
            Text { textFormat: Text.PlainText; id: ghostText; Layout.maximumWidth: 230; elide: Text.ElideRight; text: ghost.rows.length === 1 ? (ghost.rows[0].subject || qsTr("(no subject)")) : qsTr("%1 messages").arg(ghost.rows.length); color: Theme.swaTextValue; font.family: Theme.fUi; font.pixelSize: Theme.tLabel; renderType: Theme.textCrisp }
        }
    }

    // ══ UNDO SEND ═══════════════════════════════════════════════════════════════════════════════
    Rectangle { property color swaInk: Theme.swaSheetInk; SwaPool { sheet: true }
        visible: win.undoLeft > 0
        z: 80
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Theme.s8
        width: undoRow.implicitWidth + Theme.s5 * 2
        height: 48
        radius: Theme.r2
        color: Theme.mxBleed ? "transparent" : Theme.swaSheetInk
        border.width: Theme.hair
        border.color: Theme.mxBleed ? "transparent" : Theme.swaLitLook[4]
        RowLayout {
            id: undoRow
            anchors.centerIn: parent
            spacing: Theme.s4
            NyxIcon { name: "next"; size: 16; color: Theme.swaAccInk }
            Text { textFormat: Text.PlainText; text: qsTr("Sending in %1 s…").arg(win.undoLeft); color: Theme.swaTextValue; font.family: Theme.fUi; font.pixelSize: Theme.tBody; renderType: Theme.textCrisp }
            SetButton { text: qsTr("Undo"); onClicked: win.undoSend() }
            Tool { mark: qsTr("Send now"); onTapped: { undoT.stop(); win.reallySend(); } }
        }
    }

    // T-0304: THE WRITER, THE SHEETS AND THE PRINT SHEET COME IN AFTER THE WINDOW. They were built before the first message could be seen.
    // Whoever needs one sooner gets it at once: composeOn and `sheet` build theirs, setupPart(), sheetsPart() and printer() too.
    QtObject {
        id: latePace
        property int up: 0
        property bool all: false
        readonly property var host: win
        readonly property int to: 3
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
    readonly property MailCompose composer: composeLate.item as MailCompose       // there whenever composeOn is
    property MailSetup setupItem: null
    property MailSheets sheetPart: null
    signal sheetTop()
    function setupPart(): MailSetup { sheetLate.now(); return win.setupItem; }
    function sheetsPart(): MailSheets { sheetLate.now(); return win.sheetPart; }
    function printer(): PrintSheet { printLate.now(); return printLate.item as PrintSheet; }

    // ══ COMPOSE ═════════════════════════════════════════════════════════════════════════════════
    // ══ UNDO DELETE / MOVE (D4) ═════════════════════════════════════════════════════════════════
    Rectangle { property color swaInk: Theme.swaSheetInk; SwaPool { sheet: true }
        visible: win.moveUndo !== null && win.moveUndoLeft > 0 && win.undoLeft <= 0
        z: 80
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: Theme.s8
        width: moveUndoRow.implicitWidth + Theme.s5 * 2
        height: 48
        radius: Theme.r2
        color: Theme.mxBleed ? "transparent" : Theme.swaSheetInk
        border.width: Theme.hair
        border.color: Theme.mxBleed ? "transparent" : Theme.swaLitLook[4]
        RowLayout {
            id: moveUndoRow
            anchors.centerIn: parent
            spacing: Theme.s4
            NyxIcon { name: win.moveUndo ? win.moveUndo.icon : "box"; size: 16; color: Theme.swaAccInk }
            Text { textFormat: Text.PlainText; Layout.maximumWidth: 420; elide: Text.ElideRight; text: win.moveUndo ? win.moveUndo.label : ""; color: Theme.swaTextValue; font.family: Theme.fUi; font.pixelSize: Theme.tBody; renderType: Theme.textCrisp }
            SetButton { text: qsTr("Undo"); onClicked: win.undoMove() }
            Text { textFormat: Text.PlainText; text: qsTr("Ctrl+Z"); color: Theme.swaTextLabel; font.family: Theme.swaNum; font.features: Theme.swaTnum; font.pixelSize: Theme.tCaption; renderType: Theme.textCrisp }
        }
    }

    Late { id: composeLate; place: 1; want: win.composeOn; anchors.fill: parent; z: 70; sourceComponent: MailCompose { app: win; visible: composeLate.up } }

    // ══ SHEETS ══════════════════════════════════════════════════════════════════════════════════
    Late { id: sheetLate; place: 2; want: win.sheet !== ""; anchors.fill: parent; z: 85; sourceComponent: Item {
        Component.onCompleted: { win.setupItem = setupView; win.sheetPart = sheets; }
        Connections { target: win; function onSheetTop() { sheetFlick.contentY = 0; } }
        anchors.fill: parent
        visible: win.sheet !== ""
        z: 85
        Rectangle { anchors.fill: parent; color: Theme.swaVoid; opacity: 0.55 }
        // a click OUTSIDE the card closes it; the card's own MouseArea keeps clicks inside from reaching this one
        MouseArea { anchors.fill: parent; onClicked: { if (!setupView.busy && (win.accounts.length || win.sheet !== "setup") && win.sheet !== "prompt" && win.sheet !== "when") win.closeSheet(); } }
        Rectangle { property color swaInk: Theme.swaSheetInk; SwaPool { sheet: true }
            anchors.centerIn: parent
            width: Math.min(parent.width - Theme.s8 * 2, win.sheet === "prefs" || win.sheet === "rules" || win.sheet === "keys" || win.sheet === "templates" ? 820 : win.sheet === "when" ? 700 : setupSide.visible ? 1000 : 660)
            height: Math.min(parent.height - Theme.s8 * 2, sheetFlick.contentHeight + (Theme.mxBleed ? Theme.s8 : Theme.s6) * 2)
            radius: Theme.r3
            color: Theme.mxBleed ? "transparent" : Theme.swaSheetInk
            border.width: Theme.hair
            border.color: Theme.mxBleed ? "transparent" : Theme.swaSeamInk
            BoardFrame { anchors.fill: parent; anchors.margins: Theme.s3; pool: false }          // T-0218: a sheet's one wine line, inside its edge
            MouseArea { anchors.fill: parent }
            Flickable {
                id: sheetFlick
                anchors.fill: parent
                anchors.margins: Theme.mxBleed ? Theme.s8 - 6 : Theme.s6      // 6 px inside the clip for the focus rings
                readonly property int ringPad: Theme.mxBleed ? 6 : 0
                contentHeight: (win.sheet === "setup" || win.sheet === "account" ? Math.max(setupView.implicitHeight + (setupFacts.visible ? setupFacts.implicitHeight + Theme.s7 : 0), setupSide.visible ? setupSide.implicitHeight : 0) : sheets.implicitHeight) + 2 * ringPad
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                MailSetup { id: setupView; app: win; x: sheetFlick.ringPad; y: x; width: setupSide.visible ? setupSide.x - x - Theme.s8 : sheetFlick.width - 2 * x; visible: win.sheet === "setup" || win.sheet === "account" }
                MailSetupSide { id: setupSide; app: win; setup: setupView; visible: win.sheet === "setup" && setupView.step !== "provider" && win.width >= 1000; width: Math.round(sheetFlick.width * 0.42); x: sheetFlick.width - width - sheetFlick.ringPad; y: sheetFlick.ringPad; height: sheetFlick.contentHeight - 2 * y }
                MailFacts { id: setupFacts; visible: setupSide.visible && setupView.step === "address"; x: setupView.x; width: setupView.width; y: sheetFlick.contentHeight - implicitHeight - sheetFlick.ringPad }
                MailSheets { id: sheets; app: win; x: sheetFlick.ringPad; y: x; width: sheetFlick.width - 2 * x; visible: !setupView.visible }
            }
            ScrollRail { flick: sheetFlick; anchors.right: parent.right; anchors.top: parent.top; anchors.bottom: parent.bottom }
        }
    } }
    Late { id: printLate; place: 3; anchors.fill: parent; z: 91; sourceComponent: PrintSheet { onPrinted: function (msg) { win.say(msg); } } }
    AskSheet { id: ask; anchors.fill: parent; z: 95 }

    // ══ SCROLL CHECK (fence): N frames of steady scrolling through the list, frame times measured ════
    FrameAnimation {
        id: benchAnim
        property int left: 0
        property var times: []
        function start(n) { benchAnim.times = []; benchAnim.left = n; list.contentY = 0; win.benchResult = "running"; benchAnim.running = true; }
        onTriggered: {
            benchAnim.times.push(benchAnim.frameTime * 1000);
            list.contentY = Math.min(Math.max(0, list.contentHeight - list.height), list.contentY + win.rowH * 0.75);
            if (--benchAnim.left > 0) return;
            benchAnim.running = false;
            var t = benchAnim.times.slice(2).sort(function (a, b) { return a - b; }), sum = 0;
            t.forEach(function (x) { sum += x; });
            var avg = sum / Math.max(1, t.length);
            win.benchResult = JSON.stringify({ frames: t.length, rows: win.shown.length, avgMs: Math.round(avg * 10) / 10, fps: Math.round(1000 / Math.max(0.1, avg)),
                                               p95Ms: Math.round(t[Math.floor(t.length * 0.95)] * 10) / 10, worstMs: Math.round(t[t.length - 1] * 10) / 10, endY: Math.round(list.contentY) });
        }
    }
}
