#!/usr/bin/env python3
"""T-0269: what Mail's window does with a letter is done to that letter, and what it says about it is so. The real Mail window on a
stand-in helper that writes down what it is asked, in a throwaway home, offscreen (the room of test_t0264_mail_look.py).
  1. A letter of another folder, reached from the reading side: Delete, Star, Archive and Move act on it.
  2. R, F and the menu answer the letter that is shown, also when it is still being opened.
  3. A save that was refused is not told as a save: the writer stays, or the letter comes back into it.
  4. When nobody knows whether a letter went out, that is said, it comes back, and it is sent again only after a yes.
  5. No answer about the marks is not "nothing is snoozed"; one letter is "1 message".
Refused addresses and the right click: test_t0269_mail_told.py, in the same room.
Run: python3 -B tests/test_t0269_mail_window.py [parts]     exit 0 = PASS, 77 = the repository's own tests are not beside this tree"""
import json
import sys

import test_t0264_mail_look as T

A = T.A


def swap(s, old, new):
    assert s.count(old) >= 1, old
    return s.replace(old, new, 1)


H = T.HELPER
H = swap(H, "sys.stdin.read()\n", "a = [sys.stdin.read() if x == '-' else x for x in a]\nopen(os.environ['T90_OUT'] + '/asked', 'a').write(json.dumps(a) + '\\n')\n")
H = swap(H, 'if bad == "refused":', '''if bad == "offline": print(json.dumps({"ok": False, "kind": "offline", "error": "You are offline."})); sys.exit()
if bad == "unsure": print(json.dumps({"ok": False, "kind": "unsure", "error": "Not known."})); sys.exit()
if bad == "refused":''')
H = swap(H, '"depth": 0, "group": ""}]', '"depth": 0, "group": ""}] + [{"name": n, "label": n, "use": u, "unread": 0, "total": 0, "depth": 0, "group": ""} for n, u in (("Trash", "trash"), ("Archive", "archive"), ("Work", ""))]')
H = swap(H, 'if a[0] == "localsearch":', 'if a[0] in ("list", "sync") and "one=on" in mode: r["messages"] = rows[:1]\nif a[0] == "localsearch":')
H = swap(H, 'for m in rows +', 'for m in rows + [dict(row(7, "Ada Marsh", "ada@example.org", "Old plan", 30), mid="m7", in_="Work")] +')
H = swap(H, 'dict(m, acct="a", folder="INBOX")', 'dict(m, acct="a", folder=m.get("in_", "INBOX"))')
H = swap(H, "m = [x for x in rows if", 'm = [x for x in rows + [row(7, "Ada Marsh", "ada@example.org", "Old plan", 30)] if')
H = swap(H, 'if a[0] == "body":\n', 'if a[0] == "body" and "slow=" + a[3] in mode: time.sleep(1.5)\nif a[0] == "body":\n')
H = swap(H, "print(json.dumps(r))\n", '''box = {"id": "q1", "account": "a", "to": "ada@example.org", "subject": "Waiting one", "text": "Dear Ada", "sendAt": now + 9e5, "attachments": []}
if a[0] == "outbox" and "box=on" in mode: r["outbox"] = [box]
if a[0] == "outbox" and "box=unsure" in mode: r["outbox"] = [dict(box, unsure=True, sendAt=now - 60)]
if a[0] == "unqueue": r["message"] = dict(box, id="bq1"); r["draft"] = "bq1"
if a[0] == "savedraft": r["id"] = json.loads(a[1]).get("id") or "d1"
if a[0] == "queue": r["id"] = "q2"
gone = {"clean": [["Second", []]], "one": [["First", ["bob@example.org"]], ["Second", []]], "two": [["First", ["bob@example.org"]], ["Second", []], ["Third", ["kit@example.net", "eve@example.net"]]]}
if a[0] == "sendqueue": r["sent"] = [{"id": s, "subject": s, "to": "x", "refused": no} for s, no in gone.get(bad, [])]
print(json.dumps(r))
''')
T.HELPER = H
T.WINDOW = swap(T.WINDOW, "function now() { return { ", "function now() { return { cards: root.cards, chosen: m.selRows.map(function (x) { return x.subject; }), menu: Menu.open, ask: root.find(function (x) { return x.codeMarks !== undefined && x.choices !== undefined && x.open === true; }) !== null, notice: m.notice, open: m.composeOn, subj: root.writer(), body: m.body ? m.body.subject : '', ") + r"""
    function writer() { if (!m.composeOn) return ""; var t = root.find(function (x) { return typeof x.loads === "number" && typeof x.read === "function" || typeof x.saveNow === "function"; }); return t ? String(t.read().subject) : "?"; }
    function side(what) { var hit = null; root.find(function (x) { if (typeof x.picked !== "function" || !x.rows || typeof x.rows.filter !== "function") return false; var r = x.rows.filter(function (y) { return y.subject === what; }); if (r.length) hit = [x, r[0]]; return r.length > 0; }); if (hit) hit[0].picked(hit[1]); else console.warn("not beside the letter: " + what); }
    // every card Mail puts up, with whether it stays
    property var cards: []
    Component.onCompleted: Bus._toastPendingChanged.connect(function () { var p = Bus._toastPending; if (p) root.cards = root.cards.concat([[p.summary, p.body, p.sticky]]); })
    property var te: Qt.createQmlObject("import QtTest; TestEvent {}", root)
    // a real right click on the letter's row
    function right(what) { var o = root.find(function (x) { return x.m !== undefined && x.k !== undefined && x.index !== undefined && x.m && x.m.subject === what && x.height > 0; });
        if (!o) { console.warn("no such row: " + what); return; } root.te.mouseClick(o, o.width / 2, o.height / 2, Qt.RightButton, 0, -1); }
    function choose(label) { var r = Menu.items.filter(function (x) { return x.label === label; })[0]; Menu.close(); if (r) r.action(); else console.warn("not in the menu: " + label); }
"""
L = "{ id: '', account: 'a', to: 'ada@example.org', cc: '', bcc: '', subject: 'Long', text: 'Dear Ada, three pages', attachments: [] }"
WRITE = "m.compose({ to: 'ada@example.org', subject: 'Long', text: 'Dear Ada, three pages of words', rich: false });"
OLD = [(1500, "w", "m.prefs = Object.assign({}, m.prefs, { pane: 'off' }); m.selectAt(0, 0);"), (1500, "first", "root.side('Old plan');")]


def window(P, name, mode, steps):
    asked, run = [], A.qml

    def qml(w, *a, **k):
        r = run(w, *a, **k)
        f = w / "out/asked"
        asked.extend(json.loads(x) for x in f.read_text().splitlines()) if f.exists() else None
        return r
    A.qml = qml
    try:
        return T.window(P, name, mode, steps), asked
    finally:
        A.qml = run


def verbs(asked, *v):
    return [x for x in asked if x[0] in v]


def part_elsewhere(P):
    r, a = window(P, "acts", "", OLD + [(1500, "open", "m.onKey(Qt.Key_S, 0, 's');"), (900, "star", "m.move(m.targets, 'Archive', 'Moved');"), (1500, "gone", "")])
    if r:
        P.ok(r["open"]["body"] == "Old plan" and r["open"]["acts"] == ["Old plan"], "a letter of another folder is open, and is the one that is acted on", (r["open"]["body"], r["open"]["acts"]))
        f = verbs(a, "flag", "move")
        P.ok(any(x[:4] == ["flag", "a", "Work", "7"] and x[-1] == "flagged" for x in f), "Star", f)
        P.ok(any(x[:4] == ["move", "a", "Work", "7"] for x in f) and r["gone"]["body"] != "Old plan", "Move, and it leaves the page", (f, r["gone"]["body"]))
        P.ok(all(x[3] == "7" for x in f if x[-1] == "flagged" or x[0] == "move"), "   no other letter is touched", f)
    for key, txt, verb, what in (("Delete", "", "trash", "Delete"), ("E", "e", "move", "Archive")):
        r, a = window(P, what.lower(), "", OLD + [(1500, "open", "m.onKey(Qt.Key_%s, 0, '%s');" % (key, txt)), (1500, "gone", "")])
        if r:
            f = verbs(a, "trash", "move")
            P.ok(len(f) == 1 and f[0][:4] == [verb, "a", "Work", "7"] and r["gone"]["body"] != "Old plan", what, (f, r["gone"]["body"]))


def part_reply(P):
    r, a = window(P, "early", "slow=3", [(1500, "w", "m.selectAt(0, 0);"), (1500, "first", "m.selectAt(2, 0); m.onKey(Qt.Key_R, 0, 'r');"), (2500, "after", "")])
    if r:
        P.ok(r["after"]["subj"] == "Re: The map", "R while the letter is still being opened: that letter is answered, once it is there", (r["after"]["subj"], r["after"]["body"]))
    r, a = window(P, "other", "slow=3", [(1500, "w", "m.selectAt(0, 0);"), (1500, "first", "m.selectAt(2, 0); m.onKey(Qt.Key_F, 0, 'f'); m.selectAt(3, 0);"), (2500, "after", "")])
    if r:
        P.ok(not r["after"]["open"] and r["after"]["body"] == "Shelf plan", "F, and then another letter is chosen: nothing is forwarded", (r["after"]["subj"], r["after"]["body"]))
    r, a = window(P, "many", "", [(1500, "w", "m.selectAt(0, 0);"), (1500, "first", "m.selectAt(2, Qt.ControlModifier); m.onKey(Qt.Key_R, 0, 'r');"), (1200, "after", "")])
    if r:
        P.ok(not r["after"]["open"], "R with two letters chosen answers neither", (r["after"]["subj"], r["after"]["acts"]))


def part_refused(P):
    r, a = window(P, "close", "savedraft=refused", [(1500, "w", WRITE), (900, "o", "m.closeCompose(true);"), (1200, "after", "")])
    if r:
        P.ok(r["after"]["open"] and "Saved" not in r["after"]["notice"] and T.saw(r["after"], "Not saved"), "closing the writer when the draft can not be saved: it stays open and says why", (r["after"]["open"], r["after"]["notice"]))
    r, a = window(P, "closeok", "", [(1500, "w", WRITE), (900, "o", "m.closeCompose(true);"), (1200, "after", "")])
    if r:
        P.ok(not r["after"]["open"] and "Saved" in r["after"]["notice"] and verbs(a, "savedraft"), "   and when it can: it closes", (r["after"]["open"], r["after"]["notice"]))
    U = "m.prefs = Object.assign({}, m.prefs, { undoSeconds: 0 }); "
    r, a = window(P, "offline", "savedraft=refused send=offline queue=refused", [(1500, "w", U + "m.sendGo(%s, 0);" % L), (2500, "after", "")])
    if r:
        P.ok(r["after"]["subj"] == "Long" and "waits in Scheduled" not in r["after"]["notice"], "no connection and no room to keep it: the letter comes back into the writer", (r["after"]["subj"], r["after"]["notice"]))
    r, a = window(P, "later", "queue=refused", [(1500, "w", "m.sendGo(%s, Date.now() + 9e6);" % L), (1500, "after", "")])
    if r:
        P.ok(r["after"]["subj"] == "Long" and "Scheduled for" not in r["after"]["notice"], "'Send later' that can not be kept: the letter comes back", (r["after"]["subj"], r["after"]["notice"]))
    r, a = window(P, "again", "queue=refused box=on", [(1500, "w", "m.sendScheduledNow(m.outbox[0]);"), (1500, "after", "")])
    if r:
        P.ok(r["after"]["notice"] == "The mail server is not there." and not verbs(a, "sendqueue"), "'Send now' on a scheduled letter that can not be kept: the reason is said", (r["after"]["notice"], verbs(a, "sendqueue")))
    r, a = window(P, "two", "", [(1500, "w", "m.prefs = Object.assign({}, m.prefs, { undoSeconds: 2 }); m.sendGo(%s, 0); m.sendGo(%s, 0);" % (L, L.replace("Long", "Second"))), (4500, "after", "")])
    if r:
        P.ok(sorted(json.loads(x[2])["subject"] for x in verbs(a, "send")) == ["Long", "Second"], "a second letter sent while the first can still be undone: both go", [x[2][:200] for x in verbs(a, "send")])
    big = "m.sendGo(Object.assign(%s, { text: new Array(40001).join('word ') }), 0);" % L
    r, a = window(P, "big", "", [(1500, "w", U + big), (2500, "after", "")])
    if r:
        P.ok([len(json.loads(x[2])["text"]) for x in verbs(a, "send")] == [200000], "a letter of 200 000 letters reaches the helper whole", [(x[0], len(x[-1])) for x in verbs(a, "send", "savedraft")])


def part_unsure(P):
    U = "m.prefs = Object.assign({}, m.prefs, { undoSeconds: 0 }); "
    for how in ("unsure", "dead"):
        r, a = window(P, "send" + how, "send=" + how, [(1500, "w", U + "m.sendGo(%s, 0);" % L), (2500, "after", "m.trySend(Object.assign(%s, { unsure: true }), 0);" % L), (1200, "ask", "")])
        if r:
            s = r["after"]
            P.ok(s["subj"] == "Long" and "not known" in s["notice"] and len(verbs(a, "send")) == 1 and not verbs(a, "queue"), "sending ends with '%s': said as not known, the letter comes back, it is not sent again" % how, (s["subj"], s["notice"], len(verbs(a, "send"))))
            P.ok(T.saw(r["ask"], "Send this message again?"), "   and Send asks first", r["ask"]["texts"][-12:])
    r, a = window(P, "box", "box=unsure", [(1500, "w", "root.press('Scheduled');"), (900, "list", "m.sendScheduledNow(m.outbox[0]);"), (1200, "ask", "")])
    if r:
        P.ok(T.saw(r["list"], "Nobody knows whether this went out"), "a scheduled letter nobody knows about says so", r["list"]["texts"])
        P.ok(T.saw(r["ask"], "Send this message again?") and not verbs(a, "queue"), "   and 'Send now' asks first", (r["ask"]["texts"][-12:], verbs(a, "queue")))


def part_words(P):
    r, a = window(P, "marks", "marks=dead", [(1500, "w", "m.openFolder('a', '@snoozed');"), (900, "snz", "m.openFolder('a', '@followups');"), (900, "rem", "")])
    if r:
        P.ok(not T.saw(r["snz"], "Nothing is snoozed") and T.saw(r["snz"], "can't be read right now") and not T.saw(r["rem"], "No reminders."), "no answer about the marks: not 'Nothing is snoozed', not 'No reminders'", (r["snz"]["texts"], r["rem"]["texts"]))
    r, a = window(P, "one", "one=on", [(2500, "w", "m.notice = '';"), (500, "after", "")])
    if r:
        P.ok(T.saw(r["after"], "1 message ·") and not T.saw(r["after"], "1 messages"), "one letter is '1 message'", [x for x in r["after"]["texts"] if "message" in x])


T.PARTS.clear()
T.PARTS.update({"elsewhere": part_elsewhere, "reply": part_reply, "refused": part_refused, "unsure": part_unsure, "words": part_words})

if __name__ == "__main__":
    sys.exit(T.main())
