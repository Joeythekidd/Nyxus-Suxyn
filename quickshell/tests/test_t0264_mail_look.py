#!/usr/bin/env python3
"""T-0264: what Mail's new look says is true. The real Mail window on a stand-in helper, in a throwaway home, offscreen.
  1. The figures: unread, today, not answered, with files and flagged are counted from the messages in the list; the days and
     weeks go back only as far as the messages do (MailLogic.js under node).
  2. A letter: who wrote it, how many letters from that address are kept here, and what is still unread.
  3. In the smallest window nothing on the reading side is cut off.
  4. The helper answers nothing, rubbish, {} or a failure: no figure stands there, nothing is said about the writer, the letter
     itself is read as before.
  5. T-0269: no answer about the accounts is not "no accounts", a folder's copy that can not be read is not an empty folder, a
     scheduled message that can not be read is told, and a letter of the conversation opens and is the one that is acted on.
Run: python3 -B tests/test_t0264_mail_look.py [parts]     exit 0 = PASS, 77 = the repository's own tests are not beside this tree"""
import concurrent.futures, json, pathlib, shutil, subprocess, sys, tempfile, traceback

QS = pathlib.Path(__file__).resolve().parent.parent
if not (QS.parent / "tests/test_audit_pack_data_safety.py").is_file():
    print("the repository's tests are not beside this tree")
    sys.exit(77)
sys.path.insert(0, str(QS.parent / "tests"))
import test_audit_pack_data_safety as A  # noqa: E402  (its rooms and its QML runner)

HELPER = r'''import json, os, sys, time
a = sys.argv[1:]
sys.stdin.read()
now = time.time()
mode = open(os.environ["T90_OUT"] + "/mode").read().split()          # <verb>=<how it fails>
bad = dict(m.split("=") for m in mode).get(a[0], "")
if bad == "dead": sys.exit(1)
if bad == "rubbish": print("Traceback: no"); sys.exit()
if bad == "empty": print("{}"); sys.exit()
if bad == "refused": print(json.dumps({"ok": False, "error": "The mail server is not there."})); sys.exit()
def row(uid, name, addr, subject, days, **kw):
    return dict({"uid": uid, "mid": "m%d" % uid, "thread": "m%d" % uid, "subject": subject, "from": {"name": name, "email": addr}, "to": [], "cc": [], "date": now - days * 86400, "seen": True,
                 "flagged": False, "answered": False, "size": 900, "attach": False, "list": False, "snippet": "Words of " + subject, "labels": []}, **kw)
rows = [row(1, "Ada Marsh", "ada@example.org", "Lunch", 0.0005, seen=False), row(2, "Harbour Weekly", "news@example.org", "Lanterns", 1.1, seen=False, list=True),
        row(3, "Grace Holm", "grace@example.net", "The map", 2.2, attach=True), row(4, "Ada Marsh", "ada@example.org", "Shelf plan", 9.1, attach=True, answered=True, flagged=True),
        row(5, "Kit Jensen", "kit@example.net", "Mirror", 20.2)]
if "talk=on" in mode: rows[3]["thread"] = "m1"
r = {"ok": True, "prefs": {}, "presets": [], "dicts": [], "drafts": [], "outbox": [], "keyring": False, "hunspell": False, "flags": {}, "muted": {}, "snooze": [], "remind": [], "value": [], "stores": []}
if a[0] in ("accounts", "boot"): r["accounts"] = [{"id": "a", "label": "Home", "email": "sam@example.org", "name": "Sam", "colour": 0}]
if a[0] == "folders": r["folders"] = [{"name": "INBOX", "label": "Inbox", "use": "inbox", "unread": 2, "total": 5, "depth": 0, "group": ""}]
if a[0] in ("list", "sync"): r["messages"] = rows; r["arrived"] = []; r["ruled"] = []; r["total"] = 5
if bad == "lost": r["messages"] = []; r["lost"] = True
if bad == "bad": r["bad"] = 1
if a[0] == "localsearch":
    q = json.loads(a[1]); f = (q.get("from") or [""])[0]
    r["messages"] = [dict(m, acct="a", folder="INBOX") for m in rows + [row(9, "Ada Marshall", "xada@example.org", "Someone else", 3)] if f and f in m["from"]["email"]]
if a[0] == "body":
    m = [x for x in rows if str(x["uid"]) == a[3]][0]
    r.update(uid=m["uid"], subject=m["subject"], text="Hello from " + m["subject"], html="Hello from " + m["subject"], hasHtml=False, attachments=[], blocked=0, to=[], cc=[], date=m["date"], mid=m["mid"])
    r["from"] = m["from"]
print(json.dumps(r))
'''
WINDOW = r"""
    Mail { id: m; Component.onCompleted: Bus.mailOpen = true }
    function texts() { var out = []; (function walk(o, d) { if (!o || d > 70 || o.visible === false) return; if (typeof o.text === "string" && o.text.length && (o.font !== undefined || typeof o.clicked === "function")) out.push(o.text);
        var k = o.data || o.children || []; for (var i = 0; i < k.length; i++) walk(k[i], d + 1);
        if (o.contentItem && o.contentItem !== o) walk(o.contentItem, d + 1); })(m, 0); return out; }
    function idle() { return m.booted && m.started && !m.local.active && !m.net.active; }
    // words that reach past the inner edge of the reading side: the pane cuts them off there
    function past() { var out = []; (function walk(o, d) { if (!o || d > 70 || o.visible === false) return;
        if (typeof o.text === "string" && o.text.length && o.contentWidth !== undefined) { var p = o.mapToItem(m.contentItem, 0, 0); if (p.x + Math.min(o.width, o.contentWidth) > m.width - 28) out.push([o.text.slice(0, 40), Math.round(p.x), Math.round(o.width)]); }
        var k = o.children || []; for (var i = 0; i < k.length; i++) walk(k[i], d + 1); })(root.reading(), 0); return out; }
    function reading() { var hit = null; (function walk(o, d) { if (!o || hit || d > 70 || o.visible === false) return; if (String(o).indexOf("MailStage") === 0 || String(o).indexOf("MailSender") === 0) { hit = o.parent; return; }
        var k = o.data || o.children || []; for (var i = 0; i < k.length; i++) walk(k[i], d + 1);
        if (o.contentItem && o.contentItem !== o) walk(o.contentItem, d + 1); })(m, 0); return hit; }
    function find(ask) { var hit = null; (function walk(o, d) { if (!o || hit || d > 70 || o.visible === false) return; if (ask(o)) { hit = o; return; }
        var k = o.data || o.children || []; for (var i = 0; i < k.length; i++) walk(k[i], d + 1);
        if (o.contentItem && o.contentItem !== o) walk(o.contentItem, d + 1); })(m, 0); return hit; }
    function press(what) { var o = root.find(function (x) { return typeof x.tapped === "function" && (x.sub === what || x.label === what); }); if (o) o.tapped(); return !!o; }
    function now() { return { past: root.past(), w: m.width, h: m.height, texts: root.texts(), key: m.curKey, msgs: m.msgs.length, sheet: m.sheet, acts: m.targets.map(function (x) { return x.subject; }) }; }
"""
WAIT = "[function () { return root.idle(); }, function () { }, 3]"
SHOT = '[function () { return root.idle(); }, function () { root.say("%s", root.now()); try { %s } catch (e) { console.warn(e); } }, %d]'


def window(P, name, mode, steps, wide=1280):
    with A.room("t264") as w:
        (w / "out").mkdir(exist_ok=True)
        (w / "out/mode").write_text(mode)
        A.link(w, "python3")
        plan = ",\n        ".join([WAIT] * 4 + [x for ms, what, do in steps + [(300, "last", "Qt.quit();")] for x in (WAIT, SHOT % (what, do, ms // 100))])
        r, log = A.qml(w, name, WINDOW.replace("Mail { id: m;", "Mail { id: m; implicitWidth: %d; implicitHeight: 700;" % wide if wide != 1280 else "Mail { id: m;") + "    property var plan: [\n        %s\n    ]\n" % plan)
        new = [l for l in log.splitlines() if ("/mail/" in l or "Mail.qml" in l) and ("Error" in l or "Unable to assign" in l or "Binding loop" in l)]
        P.ok(not new, "%s: the new parts run without a complaint" % name, "\n".join(new[:6]))
        return r if A.got_all(P, r, [s[1] for s in steps], log, "%s, the real Mail window" % name) else None


OPEN = [(1500, "stage", "m.prefs = Object.assign({}, m.prefs, { pane: 'off' }); m.selectAt(0, 0);"), (1500, "letter", "")]
saw = lambda s, t: any(t in x for x in s["texts"])


def part_good(P):
    r = window(P, "good", "", OPEN)
    if not r:
        return
    s, t = r["stage"], r["stage"]["texts"]
    P.ok(s["msgs"] == 5 and saw(s, "unread of 5") and saw(s, "Not answered yet".upper()) and saw(s, "With files".upper()) and saw(s, "Day by day".upper()), "nothing chosen: the stage stands", t)
    at = lambda word: t[t.index(next(x for x in t if x.startswith(word))) - 1]
    P.ok(at("unread of 5") == "2", "two are unread", t)
    P.ok(at("not answered yet") == "2", "two people wait: not the list, not the answered one, not the one from three weeks ago", t)
    P.ok(at("with files") == "2" and at("flagged") == "1", "files and flags are counted", t)
    P.ok(saw(s, "New message") and saw(s, "Check for new mail"), "and what can be done from here", t)
    s, t = r["letter"], r["letter"]["texts"]
    P.ok(saw(s, "Hello from Lunch") and saw(s, "letters from this address") and t[t.index("letters from this address") - 1] == "2", "a letter: two from this address, not the one of a longer name", t)
    P.ok(saw(s, "Earlier and later".upper()) and saw(s, "Still unread".upper()), "its writer's other letter and what is still unread fill the page", t)


def part_narrow(P):
    r = window(P, "narrow", "", [(1500, "stage", "m.selectAt(0, 0);"), (1500, "letter", "")], 900)
    if r:
        P.ok(all(r[k]["w"] == 900 for k in r if k in ("stage", "letter")), "the smallest window", [r[k]["w"] for k in ("stage", "letter")])
        for k in ("stage", "letter"):
            P.ok(not r[k]["past"] and r[k]["texts"], "900 wide, the %s: no word reaches past the pane" % k, r[k]["past"])


def part_bad(P):
    with concurrent.futures.ThreadPoolExecutor(2) as ex:         # two shells at a time: A.SHELLS
        search = {how: ex.submit(window, P, "search-" + how, "localsearch=" + how, OPEN) for how in ("dead", "rubbish", "empty", "refused")}
        lists = {how: ex.submit(window, P, "list-" + how, "list=%s sync=%s" % (how, how), [(1500, "stage", "")]) for how in ("dead", "refused")}
    for how, f in search.items():
        r = f.result()
        if r:
            s = r["letter"]
            P.ok(saw(s, "Hello from Lunch") and not saw(s, "from this address") and not saw(s, "kept on this computer") and saw(s, "Still unread".upper()), "the search is %s: the letter is read, nothing is said about its writer" % how, s["texts"])
    for how, f in lists.items():
        r = f.result()
        if r:
            s = r["stage"]
            P.ok(s["msgs"] == 0 and saw(s, "No messages to count here yet") and "–" in s["texts"] and "0" not in s["texts"] and not saw(s, "Not answered yet".upper()) and not saw(s, "unread of"),
                 "the list is %s: no figure stands there" % how, s["texts"])


def part_logic(P):
    js = (QS / "MailLogic.js").read_text().replace(".pragma library", "") + r"""
var now = new Date(2026, 11, 25, 15, 0).getTime(), s = now / 1000, D = 86400;
function m(days, o) { return Object.assign({ date: s - days * D, seen: true, uid: days, from: { email: "p" + days + "@x.org" } }, o || {}); }
console.log(JSON.stringify({
  days: counts([m(0), m(3), m(3.01), m(40)], now, 1, 28), short: counts([m(0), m(3)], now, 1, 28), none: counts([], now, 1, 28), odd: counts([{}, { date: "x" }, m(-2)], now, 1, 28),
  weeks: counts([m(0), m(8), m(15)], now, 7, 26), marks: dayMarks([m(0.1), m(0.2, { seen: false }), m(1), m(-0.1)], now).map(function (x) { return x.unread; }),
  wait: waiting([m(1), m(2, { answered: true }), m(3, { list: true }), m(4, { from: { email: "no-reply@x.org" } }), m(5, { from: { email: "Me@x.org" } }), m(15), m(6, { thread: "t" }), m(7, { thread: "t" }), m(8, { from: null })], now, ["me@x.org"]).map(function (x) { return x.uid; }) }));"""
    r = subprocess.run(["node", "-"], input=js, capture_output=True, text=True, timeout=30)
    d = json.loads(r.stdout or "{}")
    P.ok(d.get("short") == [1, 0, 0, 1] and d.get("none") == [0] and d.get("odd") == [0], "days before the oldest message are not shown as days without mail", (d, r.stderr[-300:]))
    P.ok(len(d.get("days", [])) == 28 and sum(d["days"]) == 3 and d["days"][-4:] == [2, 0, 0, 1], "a day's messages stand on their day", d)
    P.ok(d.get("weeks") == [1, 1, 1] and d.get("marks") == [False, True], "weeks and today's points", d)
    P.ok(d.get("wait") == [1, 6], "who waits for an answer: people, two weeks, the newest of a conversation, never oneself", d)


def part_told(P):
    for how in ("dead", "empty"):
        r = window(P, "accounts-" + how, "accounts=" + how, [(1500, "page", "")])
        if r:
            s = r["page"]
            P.ok(saw(s, "Your accounts can't be read right now") and saw(s, "Your accounts are not gone") and saw(s, "Try again") and s["sheet"] == "", "no usable answer about the accounts (%s): it is not a first start" % how, (s["sheet"], s["texts"]))
    r = window(P, "copy", "list=lost sync=refused", [(1500, "page", "")])
    if r:
        P.ok(saw(r["page"], "The copy of this folder on this computer can't be read.") and not saw(r["page"], "Inbox zero"), "a folder's copy that can not be read is not an empty folder", r["page"]["texts"])
    r = window(P, "sched", "outbox=bad", [(1500, "page", "root.press('Scheduled');"), (1200, "open", "")])
    if r:
        P.ok(saw(r["page"], "Scheduled") and saw(r["open"], "1 message kept here can't be read right now.") and not saw(r["open"], "Nothing waiting to be sent"), "a scheduled message that can not be read is told", r["open"]["texts"])


def part_talk(P):
    r = window(P, "talk", "talk=on", [(1500, "stage", "m.selectAt(0, 0);"), (1500, "head", "root.press('Words of Shelf plan');"), (1500, "other", "root.press('Words of Lunch');"), (1500, "again", "")])
    if r:
        P.ok(saw(r["head"], "Hello from Lunch") and saw(r["head"], "In this conversation".upper()) and r["head"]["acts"] == ["Lunch"], "a letter with its conversation", r["head"]["texts"])
        s = r["other"]
        P.ok(saw(s, "Hello from Shelf plan") and not saw(s, "Opening") and saw(s, "In this conversation".upper()), "another letter of it opens, and the conversation stays", s["texts"])
        P.ok(s["acts"] == ["Shelf plan"], "what is done next is done to the letter on the page", s["acts"])
        P.ok(saw(r["again"], "Hello from Lunch") and r["again"]["acts"] == ["Lunch"], "and back", r["again"]["acts"])


PARTS = {"logic": part_logic, "good": part_good, "narrow": part_narrow, "bad": part_bad, "told": part_told, "talk": part_talk}


def main():
    work = pathlib.Path(tempfile.mkdtemp(prefix="t264-"))
    bad = n = 0
    try:
        A.TREE["qs"] = A.real("qs")
        if not A.TREE["qs"]:
            print("FAIL qs is not installed, so the real window could not be run")
            return 1
        # a screen as wide as a real one: the offscreen one is 800 wide and would hold every window to that
        (work / "screen.json").write_text(json.dumps({"screens": [{"name": "s", "x": 0, "y": 0, "width": 1920, "height": 1200, "logicalDpi": 96, "logicalBaseDpi": 96, "dpr": 1}]}))
        (work / "qs").write_text('#!/bin/bash\nexport QT_QPA_PLATFORM="offscreen:configfile=%s"\nexec "%s" "$@"\n' % (work / "screen.json", A.TREE["qs"]))
        (work / "qs").chmod(0o755)
        A.TREE["qs"] = str(work / "qs")
        A.TREE["dir"] = work / "quickshell"
        shutil.copytree(QS, A.TREE["dir"], ignore=shutil.ignore_patterns("__pycache__", "*.bak*", ".git", "archive", "tests"))
        (A.TREE["dir"] / "mail-io.py").write_text(HELPER)
        for name in sys.argv[1:] or list(PARTS):
            P = A.Part(name, PARTS[name].__name__)
            try:
                PARTS[name](P)
            except Exception:  # noqa: BLE001 - a part that breaks is a failure of that part
                P.ok(False, "the part ran to its end", traceback.format_exc()[-900:])
            print("\n%s\n%s" % (P.name, "\n".join(P.rows)))
            bad, n = bad + P.bad, n + len(P.rows)
    finally:
        shutil.rmtree(work, ignore_errors=True)
    print("\n%s: %s  %d of %d checks" % (pathlib.Path(sys.argv[0]).stem, "PASS" if not bad else "FAIL", n - bad, n))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
