#!/usr/bin/env python3
"""T-0135, Mail and the questions before something is deleted for good.

  PRP-0202  on a server without UIDPLUS, whose EXPUNGE takes out everything flagged deleted, only the chosen messages go; what
            another mail program flagged there stays, flag and all. When the server does not let us make sure, nothing goes.
            Archive, Junk and Move use each account's own folder. The real mail-io.py on a stand-in server, the real Mail.qml.
  W1-10     Enter on "Delete for good", "Empty", "Delete folder", "Delete draft", "Remove account" and Photos' "Delete
            permanently" does nothing. Tab reaches the button, and that asks for its second press. Real keys, real windows.
  PRP-0260  with no account, a saved message (.eml) is shown, and Back / Escape leads to the welcome page again.

Throwaway homes, offscreen, no session bus. Run: python3 -B tests/test_t0135_mail.py     (exit 0 = PASS)
T135_TREE=<checkout> tests another tree;  NYX_ONLY=PRP-0202,... runs some parts only
"""
import concurrent.futures, contextlib, json, os, pathlib, shutil, socket, subprocess, sys, tempfile, time, traceback
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import test_audit_pack_data_safety as A  # noqa: E402  (the rooms, the QML runner and the helpers of the T-0090 test)

HOME_QS = A.QS
A.QS = pathlib.Path(os.environ.get("T135_TREE") or A.REPO) / "quickshell"

# the repo's stand-in mail server, as one of those that know neither UIDPLUS nor MOVE; it can also refuse to list what is flagged
SERVER = """
import os, sys
sys.path.insert(0, sys.argv.pop(1)); import fake_mail as f
H = f.IMAPHandler
caps, one, uid = H.caps, H.match_one, H.uid
H.caps = lambda s: " ".join(c for c in caps(s).split() if c not in ("UIDPLUS", "MOVE"))
def match_one(self, mm, toks):
    if toks[0].upper() == "DELETED":
        toks.pop(0); return "\\\\Deleted" in mm["flags"]
    return one(self, mm, toks)
def plain_uid(self, st, tag, sub, rest):
    if sub in ("MOVE", "EXPUNGE"): self.send("%s BAD unknown UID %s\\r\\n" % (tag, sub)); return
    if sub == "SEARCH" and "DELETED" in rest and (st.path.parent / "no-list").exists(): self.send("%s NO not now\\r\\n" % tag); return
    if sub == "STORE" and " -FLAGS" in rest and (st.path.parent / "no-unflag").exists(): self.send("%s NO not now\\r\\n" % tag); return
    return uid(self, st, tag, sub, rest)
H.match_one, H.uid = match_one, plain_uid
f.main()
"""


def part_expunge(P):
    with A.room("t135") as w:
        A.link(w, "python3")
        store, port, smtp = w / "srv", A.free_port(), A.free_port()
        store.mkdir()
        srv = subprocess.Popen([sys.executable, "-B", "-c", SERVER, str(HOME_QS / "tests"), "--store", str(store), "--imap", str(port), "--smtp", str(smtp), "--user", "work@example.org", "--seed"],
                               env=A.env(w), stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        try:
            for _ in range(400):
                with contextlib.suppress(OSError):
                    socket.create_connection(("127.0.0.1", port), 0.2).close()
                    if (store / "store.json").exists():
                        break
                time.sleep(0.05)

            def io(*a, stdin=""):
                r = subprocess.run([sys.executable, "-B", str(A.QS / "mail-io.py"), *map(str, a)], input=stdin, capture_output=True, text=True, timeout=60,
                                   env=A.env(w, XDG_CONFIG_HOME=w / "h/.config", XDG_CACHE_HOME=w / "h/.cache", NYXUS_MAIL_NO_KEYRING="1"))
                return A.last_json(r.stdout) or {"raw": r.stdout, "err": r.stderr[-500:]}

            def raw(folder, *cmds):          # another mail program at the same mailbox
                import imaplib
                m = imaplib.IMAP4("127.0.0.1", port)
                m.login("work@example.org", "app-pass-1234")
                m.select(folder)
                out = [m.uid(*c) for c in cmds]
                m.logout()
                return out

            def box(folder):                 # {uid: is it flagged deleted}
                d = json.loads((store / "store.json").read_text())["folders"][folder]["msgs"]
                return {x["uid"]: "\\Deleted" in x["flags"] for x in d}

            acc = {"email": "work@example.org", "name": "Sam", "label": "Work", "imapHost": "127.0.0.1", "imapPort": port, "imapSec": "none",
                   "smtpHost": "127.0.0.1", "smtpPort": smtp, "smtpSec": "none", "provider": "other"}
            r = io("addaccount", json.dumps(acc), stdin="app-pass-1234")
            if not P.ok(r.get("ok"), "the server answers and the account is added", r):
                return
            aid = r["account"]["id"]
            io("folders", aid)
            start = box("INBOX")
            u = sorted(start)
            flagged = {u[0], u[5]}
            raw("INBOX", ("STORE", "%d,%d" % (u[0], u[5]), "+FLAGS", "(\\Deleted)"))
            r = io("move", aid, "INBOX", u[1], "Archive")
            now = box("INBOX")
            P.ok(r.get("ok") and set(now) == set(u) - {u[1]}, "Move: that message goes, the two another program had flagged stay", (r, sorted(set(u) - set(now))))
            P.ok({x for x, d in now.items() if d} == flagged, "   and are still flagged for that program", now)
            r = io("trash", aid, "INBOX", u[2])
            P.ok(r.get("ok") and set(box("INBOX")) == set(u) - {u[1], u[2]} and len(box("Trash")) == 1, "Delete (to Trash): the same", r)
            io("trash", aid, "INBOX", u[6])
            ids = sorted(box("Trash"))
            io("trash", aid, "INBOX", u[3])
            one = max(box("Trash"))
            raw("Trash", ("STORE", str(ids[0]), "+FLAGS", "(\\Deleted)"))
            r = io("trash", aid, "Trash", one, "--forever")
            P.ok(r.get("ok") and set(box("Trash")) == set(ids) and box("Trash")[ids[0]], "Delete for good: only the chosen one", (r, ids, box("Trash")))
            for switch in ("no-list", "no-unflag"):
                (store / switch).write_text("")
                before, arch = box("INBOX"), box("Archive")
                r = io("trash", aid, "Trash", ids[-1], "--forever")
                P.ok(r.get("ok") is False and "couldn't" in r.get("error", "") and set(box("Trash")) == set(ids),
                     "%s: the server does not let us make sure: nothing is deleted, and it says so" % switch, (r, box("Trash")))
                r = io("move", aid, "INBOX", u[4], "Archive")
                P.ok(r.get("ok") is False and box("INBOX") == before and box("Archive") == arch, "   nor moved, and no second copy is left", (r, box("INBOX")))
                (store / switch).unlink()
        finally:
            srv.terminate()
            srv.wait(10)


MAIL_IO = """import json, os, sys
a = sys.argv[1:]
with open(os.environ["T90_OUT"] + "/mail.log", "a") as fh: fh.write(json.dumps(a) + "\\n")
sys.stdin.read()
if a[:1] == ["openeml"] and "missing" in a[1]: print(json.dumps({"ok": False, "error": "That file is not there."})); sys.exit()
print(json.dumps({"ok": True, "prefs": {}, "presets": [], "dicts": [], "drafts": [], "outbox": [], "keyring": False, "hunspell": False, "folders": [], "messages": [], "accounts": [],
                  "path": a[1] if len(a) > 1 else "", "subject": "Notes on the engine", "text": "Hello from a file", "html": "", "from": {"name": "Ada", "email": "ada@example.org"},
                  "to": [], "cc": [], "attachments": [], "date": 1000, "mid": "<x@example.org>"}))
"""
WINDOW = r"""
    Mail { id: m; Component.onCompleted: Bus.mailOpen = true }
    function find(test) { var hit = null; (function walk(o, d) { if (!o || hit || d > 70) return; if (test(o)) { hit = o; return; }
        var k = o.data || o.children || []; for (var i = 0; i < k.length; i++) walk(k[i], d + 1);
        if (o.contentItem && o.contentItem !== o) walk(o.contentItem, d + 1); })(m, 0); return hit; }
    property var ask: null
    function sheet() { if (!root.ask) root.ask = root.find(function (o) { return typeof o.pick === "function" && o.codeMarks !== undefined && o.choices !== undefined; }); return root.ask; }
    property var keys: null
    function key(k) { if (!root.keys) root.keys = Qt.createQmlObject("import QtTest; TestEvent { }", root.sheet()); root.keys.keyClick(k, 0, -1); }
    function row(acct, folder, uid) { return { acct: acct, folder: folder, uid: uid, mid: acct + uid, subject: acct + " " + uid, from: { name: "A", email: "a@example.org" }, date: 1000 + uid,
                                               seen: true, flagged: false, thread: acct + uid, labels: [], to: [], cc: [] }; }
    function fl(uses) { return uses.map(function (u) { return { name: u[0], label: u[0], use: u[1], unread: 0 }; }); }
    function set(rows, folder) { m.booted = true; m.prefs = Object.assign({}, m.prefs, { threads: false, pane: "off", markRead: 0 });
        m.accounts = [{ id: "work", label: "Work", email: "work@example.org", colour: 0 }, { id: "home", label: "Home", email: "home@example.org", colour: 1 },
                      { id: "bare", label: "Bare", email: "bare@example.org", colour: 2 }];
        m.folders = { work: root.fl([["INBOX", "inbox"], ["Archive", "archive"], ["Junk", "junk"], ["Trash", "trash"], ["Bills", ""]]),
                      home: root.fl([["INBOX", "inbox"], ["Old Mail", "archive"], ["Bulk Mail", "junk"], ["Deleted Messages", "trash"]]), bare: root.fl([["INBOX", "inbox"]]) };
        m.acctId = "work"; m.folder = folder || "@all"; m.sheet = ""; m.msgs = rows;
        var s = {}; rows.forEach(function (r) { s[m.keyOf(r)] = true; }); m.sel = s; }
    readonly property bool ready: m.sheet === "setup" && root.sheet() !== null
    property var mixed: [root.row("work", "INBOX", 1), root.row("home", "INBOX", 2), root.row("bare", "INBOX", 3)]
"""


def part_folders(P):
    body = WINDOW + r"""
    function now() { return { left: m.msgs.map(function (x) { return x.acct; }), notice: m.notice }; }
    function idle() { return !m.net.active && (!m.moveUndo || m.moveUndo.waiting <= 0); }
    property var plan: [
        [function () { return root.ready; }, function () { root.set(root.mixed); m.archive(); }, 3],
        [root.idle, function () { root.say("archive", root.now()); root.set(root.mixed.slice().reverse()); m.junk(); }, 2],
        [root.idle, function () { root.say("junk", root.now()); root.set(root.mixed); m.moveTo(root.mixed, "trash"); }, 2],
        [root.idle, function () { root.say("block", root.now()); root.set(root.mixed); m.moveMenuRows(root.mixed).filter(function (r) { return r.label === "Archive"; })[0].action(); }, 2],
        [root.idle, function () { root.say("menu", root.now()); root.set(root.mixed); m.moveMenuRows(root.mixed).filter(function (r) { return r.label === "Bills"; })[0].action(); }, 2],
        [root.idle, function () { root.say("bills", root.now()); root.set([root.row("bare", "INBOX", 3)]); m.archive(); }, 2],
        [root.idle, function () { root.say("none", root.now()); root.set([root.row("home", "INBOX", 2)]); m.archive(); }, 2],
        [root.idle, function () { root.say("one", root.now()); Qt.quit(); }, 2]
    ]
"""
    with A.room("t135f") as w:
        A.link(w, "python3")
        rows, log = A.qml(w, "folders", body)
        if not A.got_all(P, rows, ["archive", "junk", "block", "menu", "bills", "none", "one"], log, "the real Mail window"):
            return
        did = [a[1:] for a in map(json.loads, (w / "out/mail.log").read_text().splitlines()) if a[0] == "move"]
        want = {"archive": [["home", "INBOX", "2", "Old Mail"], ["work", "INBOX", "1", "Archive"]], "junk": [["home", "INBOX", "2", "Bulk Mail"], ["work", "INBOX", "1", "Junk"]],
                "block": [["home", "INBOX", "2", "Deleted Messages"], ["work", "INBOX", "1", "Trash"]], "menu": [["home", "INBOX", "2", "Old Mail"], ["work", "INBOX", "1", "Archive"]]}
        for i, (k, v) in enumerate(want.items()):
            P.ok(sorted(did[2 * i:2 * i + 2]) == v, "%s, mail of three accounts: each to its own account's folder" % k, did)
            P.ok(rows[k]["left"] == ["bare"] and "1 stayed" in rows[k]["notice"], "   and the one whose account has none stays, and that is said (%s)" % rows[k]["notice"], rows[k])
        P.ok(did[8:9] == [["work", "INBOX", "1", "Bills"]] and rows["bills"]["left"] == ["home", "bare"], "a folder only one account has: only its messages go there", did[8:])
        P.ok("no Archive folder" in rows["none"]["notice"] and rows["none"]["left"] == ["bare"], "an account without an Archive: said, nothing moved", rows["none"])
        P.ok(did[9:] == [["home", "INBOX", "2", "Old Mail"]] and rows["one"]["notice"] == "Archived", "one message: as before", (did[9:], rows["one"]))


QUESTIONS = (("Delete for good", "trash", 'root.set([root.row("work", "Trash", 9)], "Trash"); m.trash();'), ("Empty", "empty", 'root.set([]); m.emptyFolder("work", { name: "Trash", label: "Trash", use: "trash" });'),
             ("Delete folder", "rmfolder", 'root.set([]); m.deleteFolder("work", { name: "Bills", label: "Bills", use: "" });'),
             ("Remove account", "removeaccount", 'root.set([]); m.removeAccount(m.accounts[0]);'),
             ("Delete draft", "dropdraft", 'root.set([]); m.folder = "@drafts"; m.drafts = [{ id: "d7", subject: "Half a letter", to: "ada@example.org", at: 1000, saved: 1000 }]; m.sel = {}; m.curKey = m.keyOf(m.shown[0]); m.trash();'))


def part_enter(P):
    steps, plan = [], ['[function () { return root.ready; }, function () { root.set([]); }, 3]']
    for i, (_name, _verb, do) in enumerate(QUESTIONS):
        plan += ['[150, function () { %s }]' % do,
                 '[400, function () { root.say("up%d", { shown: root.sheet().shown, title: root.sheet().title }); root.key(Qt.Key_Return); root.key(Qt.Key_Enter); root.key(Qt.Key_Return); }]' % i,
                 '[150, function () { root.say("enter%d", { shown: root.sheet().shown }); if (!root.sheet().shown) return; root.key(Qt.Key_Tab); root.key(Qt.Key_Tab); root.key(Qt.Key_Return); }]' % i,
                 '[150, function () { root.say("armed%d", { shown: root.sheet().shown }); if (root.sheet().shown) root.key(Qt.Key_Return); }]' % i,
                 '[250, function () { root.say("done%d", { shown: root.sheet().shown }); if (root.sheet().shown) root.sheet().pick(""); }]' % i]
        steps += ["up%d" % i, "enter%d" % i, "armed%d" % i, "done%d" % i]
    # a question about something that can be taken back keeps its Enter
    plan += ['[150, function () { root.set([]); m.blockSender("spam@example.org", false); }]', '[400, function () { root.say("b0", { shown: root.sheet().shown }); root.key(Qt.Key_Return); }]',
             '[200, function () { root.say("b1", { shown: root.sheet().shown, notice: m.notice }); Qt.quit(); }]']
    with A.room("t135e") as w:
        A.link(w, "python3")
        rows, log = A.qml(w, "enter", WINDOW + "    property var plan: [\n        %s\n    ]\n" % ",\n        ".join(plan))
        if not A.got_all(P, rows, steps + ["b0", "b1"], log, "the real Mail window"):
            return
        did = [a[0] for a in map(json.loads, (w / "out/mail.log").read_text().splitlines())]
        for i, (name, verb, _do) in enumerate(QUESTIONS):
            P.ok(rows["up%d" % i]["shown"] and rows["enter%d" % i]["shown"], "%s: Enter three times, and the question still stands (%s)" % (name, rows["up%d" % i]["title"]), rows["enter%d" % i])
            P.ok(rows["armed%d" % i]["shown"] and not rows["done%d" % i]["shown"] and did.count(verb) == 1, "   Tab to its button, Enter arms it, Enter again does it, once", (rows["armed%d" % i], rows["done%d" % i], did.count(verb)))
        P.ok(rows["b0"]["shown"] and not rows["b1"]["shown"] and "is blocked" in rows["b1"]["notice"], "Block a sender: Enter still answers", rows["b1"])


def part_eml(P):
    body = WINDOW + r"""
    function shows(t) { var hit = root.find(function (o) { return o.text === t && o.visible === true && o.font !== undefined; }); return !!hit; }
    function now() { return { mail: root.shows("Notes on the engine"), welcome: root.shows("All your mail, in Nyxus"), sheet: m.sheet, notice: m.notice, title: m.subtitleText }; }
    property var plan: [
        [function () { return root.ready; }, function () { m.openEmlPath("/tmp/engine.eml"); }, 3],                  // as a double click in Files does: the set-up sheet is up
        [600, function () { root.say("file", root.now()); m.onKey(Qt.Key_Escape, 0, ""); }],
        [300, function () { root.say("back", root.now()); m.prefs = Object.assign({}, m.prefs, { pane: "off" }); m.openEmlPath("/tmp/engine.eml"); }],
        [600, function () { root.say("off", root.now()); m.loadAccounts(true); }],
        [600, function () { root.say("later", root.now()); m.openEmlPath("/tmp/missing.eml"); }],
        [600, function () { root.say("missing", root.now()); root.set([]); m.openEmlPath("/tmp/engine.eml"); }],
        [600, function () { root.say("account", root.now()); Qt.quit(); }]
    ]
"""
    with A.room("t135m") as w:
        A.link(w, "python3")
        rows, log = A.qml(w, "eml", body)
        if not A.got_all(P, rows, ["file", "back", "off", "later", "missing", "account"], log, "the real Mail window"):
            return
        P.ok(rows["file"]["mail"] and not rows["file"]["welcome"] and rows["file"]["sheet"] == "", "no account: the saved message is on the screen, not behind the welcome or the set-up", rows["file"])
        P.ok(rows["back"]["welcome"] and not rows["back"]["mail"], "Escape: the welcome page again", rows["back"])
        P.ok(rows["off"]["mail"] and not rows["off"]["welcome"], "with the reading pane off: the same", rows["off"])
        P.ok(rows["later"]["mail"] and rows["later"]["sheet"] == "", "the list of accounts arrives later: no set-up sheet over the message", rows["later"])
        P.ok(rows["missing"]["welcome"] and not rows["missing"]["mail"] and "not there" in rows["missing"]["notice"], "a file that does not open: the welcome page says why", rows["missing"])
        P.ok(rows["account"]["mail"] and not rows["account"]["welcome"], "with an account: shown as before", rows["account"])


def part_photos(P):
    body = r"""
    FloatingWindow { id: fw; implicitWidth: 1100; implicitHeight: 760; visible: true
        QtObject { id: wn; property string notice: ""; property var noticeRun: null; property bool active: true; property real x: 0; property real y: 0; function say(t) { } function holdNotice() { } function runNoticeUndo() { } }
        PhotosLib { id: pl }
        PhotosLibrary { id: lv; anchors.fill: parent; lib: pl; win: wn } }
    property var ask: null
    function sheet() { if (!root.ask) (function walk(o, d) { if (!o || root.ask || d > 40) return; if (o.primaryDanger === true && o.shown === true) { root.ask = o; return; }
        var k = o.data || o.children || []; for (var i = 0; i < k.length; i++) walk(k[i], d + 1); })(lv, 0); return root.ask; }
    property var keys: null
    function key(k) { if (!root.keys) root.keys = Qt.createQmlObject("import QtTest; TestEvent { }", lv); root.keys.keyClick(k, 0, -1); }
    function now() { return { shown: root.sheet() ? root.sheet().shown : null, focus: root.sheet() ? root.sheet().activeFocus : null }; }
    property var plan: [
        [900, function () { lv.askPurge(["a.jpg", "b.jpg"]); }],
        [500, function () { root.say("up", root.now()); root.key(Qt.Key_Return); root.key(Qt.Key_Enter); }],
        [300, function () { root.say("enter", root.now()); if (!root.sheet().shown) lv.askPurge(["a.jpg", "b.jpg"]); }],
        [500, function () { root.key(Qt.Key_Tab); root.key(Qt.Key_Return); }],                        // the first button is Cancel
        [300, function () { root.say("cancel", root.now()); lv.askPurge(["a.jpg", "b.jpg"]); }],
        [500, function () { root.key(Qt.Key_Return); root.key(Qt.Key_Tab); root.key(Qt.Key_Tab); root.key(Qt.Key_Tab); root.key(Qt.Key_Tab); }],
        [200, function () { root.say("tabs", root.now()); root.key(Qt.Key_Left); root.key(Qt.Key_Right); root.key(Qt.Key_Return); }],
        [200, function () { root.say("armed", root.now()); root.key(Qt.Key_Return); }],
        [400, function () { root.say("done", root.now()); Qt.quit(); }]
    ]
"""
    with A.room("t135p") as w:
        A.link(w, "python3")
        rows, log = A.qml(w, "photos", body)
        if not A.got_all(P, rows, ["up", "enter", "cancel", "tabs", "armed", "done"], log, "the real Photos library"):
            return
        f = w / "out/photos.log"
        did = [a for a in map(json.loads, f.read_text().splitlines()) if a[0] == "purge"] if f.exists() else []
        P.ok(rows["up"]["shown"] and rows["up"]["focus"] and rows["enter"]["shown"], "Delete permanently: Enter does nothing, the question still stands", rows)
        P.ok(rows["cancel"]["shown"] is False, "Tab, Enter: that is Cancel", rows["cancel"])
        P.ok(rows["tabs"]["shown"] and rows["tabs"]["focus"], "however often Tab is pressed, the keyboard stays with the question", rows["tabs"])
        P.ok(rows["armed"]["shown"] and rows["done"]["shown"] is False and did == [["purge", "a.jpg", "b.jpg"]], "the red button: Enter arms it, Enter again deletes, once", (rows["armed"], rows["done"], did))


PHOTOS_IO = """import json, os, sys
with open(os.environ["T90_OUT"] + "/photos.log", "a") as fh: fh.write(json.dumps(sys.argv[1:]) + "\\n")
print(json.dumps({"ok": True, "items": [], "purged": 2, "sections": {}, "albums": [], "count": 0}))
"""
PARTS = [("PRP-0202", "servers without UIDPLUS", part_expunge), ("PRP-0202w", "each account's own folder", part_folders), ("W1-10", "Enter never deletes for good: Mail", part_enter),
         ("W1-10p", "Enter never deletes for good: Photos", part_photos), ("PRP-0260", "a saved message with no account", part_eml)]


def main():
    only = {x for x in os.environ.get("NYX_ONLY", "").split(",") if x}
    work = pathlib.Path(tempfile.mkdtemp(prefix="t135-tree-"))
    try:
        A.TREE["qs"] = A.real("qs")
        if not A.TREE["qs"]:
            print("FAIL qs is not installed, so the real QML could not be run")
            return 1
        A.TREE["dir"] = work / "quickshell"
        shutil.copytree(A.QS, A.TREE["dir"], ignore=shutil.ignore_patterns("__pycache__", "*.bak*", ".git", "archive", "tests"))
        (A.TREE["dir"] / "mail-io.py").write_text(MAIL_IO)
        (A.TREE["dir"] / "photos-io.py").write_text(PHOTOS_IO)

        def one(job):
            P = A.Part(job[0], job[1])
            try:
                job[2](P)
            except Exception:  # noqa: BLE001 - a part that breaks is a failure of that part, the others still count
                P.ok(False, "the part ran to its end", traceback.format_exc()[-900:])
            return P
        with concurrent.futures.ThreadPoolExecutor(3) as ex:
            parts = list(ex.map(one, [p for p in PARTS if not only or p[0] in only]))
    finally:
        shutil.rmtree(work, ignore_errors=True)
    for P in parts:
        print("\n%s: %s\n%s" % (P.name, P.title, "\n".join(P.rows)))
    bad = sum(P.bad for P in parts)
    print("\ntest_t0135_mail: %s" % ("PASS" if not bad else "FAIL (%d)" % bad))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
