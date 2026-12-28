#!/usr/bin/env python3
"""T-0269: two more things about Mail's window, in the room of test_t0269_mail_window.py (a file of their own, so that neither comes
near the time a test may take).
  1. An address the server refused of a scheduled letter is told and stays told: Mail open or closed, one letter or several.
  2. A right click changes neither what is open nor what is chosen: R and F answer the open letter afterwards, and the menu acts on
     its own letter.
Run: python3 -B tests/test_t0269_mail_told.py [parts]     exit 0 = PASS, 77 = the repository's own tests are not beside this tree"""
import sys

import test_t0269_mail_window as W


def part_told(P):
    told = lambda s, *w: [c for c in s["cards"] if all(x in c[1] for x in w)]
    for how in ("open", "closed"):
        go = ("Bus.mailOpen = false; " if how == "closed" else "") + "m.sendQueue();"
        r, a = W.window(P, "one" + how, "sendqueue=one", [(1500, "w", go), (1500, "after", "")])
        if r:
            s = r["after"]
            c = told(s, "First", "bob@example.org")
            P.ok(len(c) == 1 and c[0][2] is True, "Mail %s, two letters go and the first one's address is refused: a card names both, and stays" % how, s["cards"])
            P.ok("bob@example.org" in s["notice"] and "Second" not in s["notice"], "   the good news of the second one does not take its place", s["notice"])
            good = told(s, "Second")
            P.ok(len(good) == (how == "closed") and not any("First" in x[1] or x[2] for x in good), "   'Scheduled mail sent' is said of the second alone, and only when Mail is closed", s["cards"])
    r, a = W.window(P, "two", "sendqueue=two", [(1500, "w", "Bus.mailOpen = false; m.sendQueue();"), (1500, "after", "")])
    if r:
        s = r["after"]
        P.ok(len(told(s, "First", "bob@example.org")) == 1 and len(told(s, "Third", "kit@example.net", "eve@example.net")) == 1 and all(x in s["notice"] for x in ("bob@", "kit@", "eve@")), "two letters with refused addresses: each is told", (s["cards"], s["notice"]))
    for how in ("open", "closed"):
        r, a = W.window(P, "clean" + how, "sendqueue=clean", [(1500, "w", ("Bus.mailOpen = false; " if how == "closed" else "") + "m.sendQueue();"), (1500, "after", "")])
        if r:
            s = r["after"]
            P.ok(s["notice"] == "Sent “Second” as scheduled" and [c[2] for c in s["cards"]] == [False] * (how == "closed"), "Mail %s, nothing refused: said as before" % how, (s["notice"], s["cards"]))


def part_right(P):
    FIRST = [(1500, "w", "m.selectAt(0, 0);"), (1500, "first", "root.right('The map');")]
    for key, txt, want in (("R", "r", "Re: Lunch"), ("F", "f", "Fwd: Lunch")):
        r, a = W.window(P, "shut" + txt, "", FIRST + [(900, "menu", "Menu.close();"), (600, "shut", "m.onKey(Qt.Key_%s, 0, '%s');" % (key, txt)), (1500, "after", "")])
        if r:
            P.ok(r["menu"]["menu"] and r["menu"]["body"] == "Lunch" and r["menu"]["acts"] == ["Lunch"], "a right click on another letter: the menu is there, and the open letter stays the one that is acted on", (r["menu"]["menu"], r["menu"]["body"], r["menu"]["acts"]))
            P.ok(r["after"]["subj"] == want, "   the menu is left, then %s: the open letter" % key, (r["after"]["subj"], r["after"]["body"]))
    r, a = W.window(P, "star", "", FIRST + [(900, "menu", "root.choose('Star');"), (900, "starred", "m.onKey(Qt.Key_R, 0, 'r');"), (1500, "after", "")])
    if r:
        f = [x for x in W.verbs(a, "flag") if x[-1] == "flagged"]
        P.ok([x[3] for x in f] == ["3"] and r["after"]["subj"] == "Re: Lunch", "Star in the menu is for the menu's letter, and R afterwards for the open one", (f, r["after"]["subj"]))
    MANY = [(1500, "w", "m.selectAt(0, 0);"), (1500, "first", "m.selectAt(1, Qt.ControlModifier);"), (600, "two", "root.right('The map');")]
    r, a = W.window(P, "reply", "", MANY + [(900, "menu", "root.choose('Reply');"), (1500, "after", "")])
    if r:
        P.ok(sorted(r["menu"]["chosen"]) == ["Lanterns", "Lunch"], "a right click beside two chosen letters leaves them chosen", r["menu"]["chosen"])
        P.ok(r["after"]["subj"] == "Re: The map", "   and Reply in its menu answers the menu's letter", (r["after"]["subj"], r["after"]["body"]))
    r, a = W.window(P, "del", "", MANY + [(900, "menu", "root.choose('Delete');"), (1500, "after", "")])
    if r:
        f = W.verbs(a, "trash", "move")
        P.ok(len(f) == 1 and f[0][:4] == ["trash", "a", "INBOX", "3"] and r["after"]["body"] == "Lunch", "   and Delete deletes that one alone; the open letter stays on the page", (f, r["after"]["body"]))
    r, a = W.window(P, "delmany", "", MANY[:2] + [(600, "two", "root.right('Lanterns');"), (900, "menu", "root.choose('Delete');"), (1500, "after", "")])
    if r:
        f = W.verbs(a, "trash", "move")
        P.ok(len(f) == 1 and sorted(f[0][3].split(",")) == ["1", "2"], "Delete in the menu of one of two chosen letters deletes both", f)
    # should what is chosen and what is on the page ever part again, the letter is opened first and then answered
    r, a = W.window(P, "apart", "", [(1500, "w", "m.selectAt(0, 0);"), (1500, "first", "m.curKey = m.keyOf(m.shown[2]); m.onKey(Qt.Key_R, 0, 'r');"), (1800, "after", "")])
    if r:
        P.ok(r["after"]["subj"] == "Re: The map" and r["after"]["body"] == "The map", "R while the page holds another letter than the chosen one: the chosen one is opened and answered", (r["after"]["subj"], r["after"]["body"]))


W.T.PARTS.clear()
W.T.PARTS.update({"told": part_told, "right": part_right})

if __name__ == "__main__":
    sys.exit(W.T.main())
