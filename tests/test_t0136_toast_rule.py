#!/usr/bin/env python3
"""T-0136 (VER-0336): when a notification that is REPLACED again and again may open a card.

  many    more senders than card places, each of them ticking: the cards stand still, the pill says how many wait
  looks   only the buttons, the picture or the icon change: the card follows, and every button answers its sender
  rule    a card the person closed stays away; one that left by itself comes back for new words, not for a tick
The real Toasts and Sys on a private session bus, fed by real Notify calls with replaces_id.
Run: python3 tests/test_t0136_toast_rule.py   (exit 0 = PASS)
"""
import concurrent.futures, pathlib, sys
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from test_t0136_shellrun import run, checker  # noqa: E402

ENTRY = r'''
import Quickshell
import Quickshell.Io
import QtQuick
ShellRoot {
    id: root
    Bar { screen: Quickshell.screens[0] }
    Toasts { id: toasts }
    property var told: []       // what the senders heard back
    property var seen: []       // the live cards, sampled: "name#card number"
    Connections { target: Prefs; function onStageNote(app, title, body) { root.told.push("bar " + title + "/" + body); } }
    Process {
        running: true
        command: ["@GDBUS@", "monitor", "--session", "--dest", "org.freedesktop.Notifications"]
        stdout: SplitParser {
            onRead: function (l) {
                var m = l.match(/ActionInvoked \(uint32 (\d+), '([^']*)'/);
                if (m) root.told.push(m[1] + " " + m[2]);
            }
        }
    }
    function live() {
        var out = [], piles = [toasts.cornerPile, toasts.heroPile];
        for (var p = 0; p < piles.length; p++)
            for (var i = 0; i < piles[p].count; i++)
                if (!piles[p].goneAt(i)) out.push({ pile: piles[p], key: piles[p].keyAt(i), card: piles[p].cardAt(i) });
        return out;
    }
    function label(a) { try { return a ? a.text : "DEAD"; } catch (e) { return "DEAD"; } }
    function say(step) {
        console.log("T0136 " + JSON.stringify({ step: step, told: root.told, seen: root.seen, opened: toasts.cornerPile.seq + toasts.heroPile.seq,
            pill: toasts.cornerPile.overflow + toasts.heroPile.overflow, icons: root.live().map(function (x) { return x.card.iconSrc; }),
            inbox: Sys.notifications.values.map(function (n) { return n.id + ":" + n.summary + "/" + n.body; }),
            cards: root.live().map(function (x) { return x.card.summary + "/" + x.card.body + "/" + x.card.actions.map(root.label).join("+") + "/" + x.card.urgency; }) }));
        root.told = []; root.seen = [];
    }
    function sample() { root.seen.push(root.live().map(function (x) { return x.card.summary + "#" + x.key; }).join(",")); }
    // what a press on the button does: the sender hears it and the card closes
    function press(n) { var l = root.live(); if (l.length) l[0].card.actionTriggered(n); }
    function shut() { toasts.cornerPile.closeAllCards(); toasts.heroPile.closeAllCards(); }
    Process { id: tool }
    // n REPLACES SUMMARY BODY ACTIONS HINTS ICON; x ID (the sender ends it)
    function sh(t) {
        tool.command = ["bash", "-c", "C='@GDBUS@ call --session --dest org.freedesktop.Notifications --object-path /org/freedesktop/Notifications --method org.freedesktop.Notifications.'; "
            + "S=\"['stop', 'Stop']\"; R=\"{'resident': <true>}\"; U=\"{'resident': <true>, 'urgency': <byte 2>}\"; "
            + "n() { ${C}Notify Web $1 \"$6\" \"$2\" \"$3\" \"${4:-[]}\" \"${5:-$R}\" 60000 >/dev/null; }; x() { ${C}CloseNotification $1 >/dev/null; }; " + t];
        tool.running = true;
    }
    property int at: 0
    property var plan: [@PLAN@]
    Timer {
        id: tick
        interval: root.plan[0][0]; running: true
        onTriggered: {
            var f = root.plan[root.at][1]; root.at++;
            try { f(); } catch (e) { console.log("T0136-THREW " + root.at + " " + e); }
            if (root.at < root.plan.length) { tick.interval = root.plan[root.at][0]; tick.restart(); } else Qt.quit();
        }
    }
}
'''


def go(plan, seconds):
    steps = ",\n".join("[%d, function () { %s }]" % s for s in plan)
    return run(ENTRY.replace("@PLAN@", steps), settings={"toast_seconds": seconds}, seconds=60)


def sh(t):
    return "root.sh(%s);" % __import__("json").dumps(t)


MANY = [
    (2500, sh('for i in 1 2 3 4 5; do n 0 f$i 0% "$S"; done')),
    (1500, 'root.say("five");' + sh('for s in 1 2 3 4 5 6; do for i in 1 2 3 4 5; do n $i f$i "$s 0%" "$S"; done; sleep 0.5; done'))] + [(400, "root.sample();")] * 10 + [
    (1500, 'root.say("ticked");' + sh('n 1 f1-new x "$S"; n 2 f2 "still running" "$S"')),
    (1200, 'root.say("capped-renamed");' + sh('n 1 f1 failed "$S" "$U"')),
    (1200, 'root.say("capped-urgent");' + sh('for s in 1 2 3; do for i in 2 3 4 5; do n $i f$i "$s" "$S"; done; n 1 f1 "failed $s" "$S" "$U"; done')),
    (1800, 'root.say("ticked-again");' + sh("x 2")),
    (1000, 'root.say("capped-ended"); Sys.notifications.values.filter(function (n) { return n.id === 3; })[0].dismiss();'),
    (1000, 'root.say("capped-put-away"); root.shut();'),
    (1200, sh('n 0 g1 0 "$S"; n 0 g2 0 "$S"; n 0 g3 0 "$S"; n 0 g4 0 "$S"')),
    (1500, 'root.say("next-four"); root.shut();'),
    (1200, sh('for s in 1 2; do for i in 6 7 8 9; do n $i g "$s" "$S"; done; done')),
    (1500, 'root.say("all-closed-ticked");' + sh('n 0 h1 0 "$S"; n 0 h2 0 "$S"; n 0 h3 0 "$S"; x 10; n 0 h4 0 "$S"; n 0 h5 0 "$S"')),
    (1800, 'root.say("ended-then-capped");')]
LOOKS = [
    (2500, sh("n 0 Song Artist \"['pause', 'Pause']\"")),
    (1200, 'root.say("pause");' + sh("n 1 Song Artist \"['play', 'Play']\"")),
    (1200, 'root.say("play");' + sh("n 1 Song Artist \"['play', 'Resume']\"")),
    (1200, 'root.say("same-id-new-label");' + sh("n 1 Song Artist \"[]\"; n 1 Song Artist \"['play', 'Resume']\"")),
    (1200, 'root.say("away-and-back");' + sh("n 1 Song Artist \"['play', 'Resume']\" \"$R\" /tmp/t36-icon.png")),
    (1200, 'root.say("icon");' + sh("n 1 Song Artist \"['play', 'Resume']\" \"{'resident': <true>, 'image-path': <'/tmp/t36-cover.png'>}\" /tmp/t36-icon.png")),
    (1200, 'root.say("picture"); Sys.dnd = true;' + sh("n 1 Song Artist \"['pause', 'Pause']\"")),
    (1200, 'root.say("held-back"); root.press(0);'),
    (900, 'root.say("pressed"); Sys.dnd = false;' + sh("n 1 Song Artist \"['play', 'Play']\"")),
    (1200, 'root.say("answered-then-changed");' + sh('n 0 Update "is ready"')),
    (1200, 'root.say("on-the-bar");' + sh("n 2 Update \"is ready\" \"[]\" \"$R\" /tmp/t36-icon.png")),
    (1200, 'root.say("bar-icon");' + sh("n 2 Update \"is ready\" \"['go', 'Restart now']\"")),
    (1200, 'root.say("bar-buttons"); root.press(0);'),
    (900, 'root.say("bar-pressed");')]
RULE = [
    # closed by the person
    (2500, sh('n 0 Downloading 1% "$S"')),
    (1000, 'root.say("up"); root.shut();' + sh('for s in 2 3 4; do sleep 0.3; n 1 Downloading $s% "$S"; done')),
    (2200, 'root.say("closed-ticks");' + sh("n 1 Finished a.iso \"['open', 'Open']\"")),
    (1200, 'root.say("closed-renamed");' + sh('n 1 Failed "disk full" "$S" "$U"')),
    (1200, 'root.say("closed-urgent"); root.shut();' + sh('n 1 Failed "disk still full" "$S" "$U"')),
    (1200, 'root.say("closed-urgent-ticks");' + sh('n 1 Downloading again "$S"; sleep 0.3; n 1 Failed again "$S" "$U"')),
    (1500, 'root.say("urgent-anew"); root.shut();'),
    # left by itself (2 s)
    (700, sh('n 0 Copying 1% "$S"')),
    (1000, 'root.say("t-up");'),
    (2500, 'root.say("t-left");' + sh('for s in 2 3 4; do n 2 Copying $s% "$S"; sleep 0.3; done')),
    (1800, 'root.say("t-ticks");' + sh("n 2 Copied \"all of it\" \"['open', 'Open']\"")),
    (1000, 'root.say("t-new-words");'),
    (2500, 'root.say("t-left-again");' + sh("n 2 Copied \"all of it, checked\" \"['open', 'Open']\"")),
    (1000, 'root.say("t-same-words");' + sh('n 2 "Uploading 1%" x "$S"')),
    (1000, 'root.say("t-percent");'),
    (2500, sh('n 2 "Uploading 2.5 %" x "$S"')),
    (1000, 'root.say("t-new-percent");' + sh('n 2 "Uploading 3%" x "$S" "$U"')),
    (1000, 'root.say("t-urgent"); root.shut();'),
    # the bar's line goes on being told
    (700, sh('n 0 Volume 10%; sleep 0.3; n 3 Volume 20%')),
    (1400, 'root.say("bar");')]
with concurrent.futures.ThreadPoolExecutor(3) as pool:
    many, looks, rule = pool.map(lambda a: go(*a), [(MANY, 60), (LOOKS, 60), (RULE, 2)])
ok, finish = checker("test_t0136_toast_rule")
if None in (many[0], looks[0], rule[0]):
    ok(False, "the real run could not start: %s" % (many[1] or looks[1] or rule[1]))
    finish()
for name, r in (("many", many), ("looks", looks), ("rule", rule)):
    threw = [line for line in r[2].split("\n") if "T0136-THREW" in line]
    ok(r[1] == "" and not threw, "%s: no QML error %s %s" % (name, r[1], threw))


def reader(r):
    def g(step, key="cards"):
        return (r[0].get(step) or {}).get(key)
    return g


g = reader(many)
ok(len(g("five") or []) == 3 and g("five", "pill") == 2, "five senders, three places: three cards, two wait (%s, +%s)" % (g("five"), g("five", "pill")))
ok(g("ticked", "opened") == 5 and g("ticked", "pill") == 2 and set(g("ticked", "seen") or []) == {"f3#3,f4#4,f5#5"},
   "each ticked six times: the same three cards, not one more, still two waiting (%s opened, +%s, %s)" % (g("ticked", "opened"), g("ticked", "pill"), sorted(set(g("ticked", "seen") or []))))
ok(g("ticked") == ["f%d/6 0%%/Stop/normal" % i for i in (3, 4, 5)] and "1:f1/6 0%" in g("ticked", "inbox"), "cards and inbox have the last tick (%s)" % g("ticked"))
ok(g("capped-renamed", "opened") == 5 and g("capped-renamed", "pill") == 2, "one that waits changes its words: it goes on waiting, counted once (+%s)" % g("capped-renamed", "pill"))
ok(g("capped-urgent") == ["f4/6 0%/Stop/normal", "f5/6 0%/Stop/normal", "f1/failed/Stop/critical"] and g("capped-urgent", "pill") == 2,
   "it turns urgent: it gets a card, the oldest one waits instead (%s, +%s)" % (g("capped-urgent"), g("capped-urgent", "pill")))
ok(g("ticked-again", "opened") == 6 and g("ticked-again", "pill") == 2, "all tick on, the urgent one too: nothing opens (%s, +%s)" % (g("ticked-again"), g("ticked-again", "pill")))
ok(g("capped-ended", "pill") == 1, "the sender ends one that waits: one less (+%s)" % g("capped-ended", "pill"))
ok(g("capped-put-away", "pill") == 0, "the other is put away in the inbox: none waits (+%s)" % g("capped-put-away", "pill"))
ok(g("next-four", "pill") == 1 and len(g("next-four") or []) == 3, "four new ones: the count starts anew (%s, +%s)" % (g("next-four"), g("next-four", "pill")))
ok(g("all-closed-ticked") == [] and g("all-closed-ticked", "pill") == 0, "all closed by the person, all tick on: nothing (%s)" % g("all-closed-ticked"))
ok(g("ended-then-capped") == ["h%d/0/Stop/normal" % i for i in (3, 4, 5)] and g("ended-then-capped", "pill") == 1,
   "the cap takes two, one of them already ended by its sender: one waits (+%s, %s)" % (g("ended-then-capped", "pill"), g("ended-then-capped", "inbox")))

g = reader(looks)
ok(g("pause") == ["Song/Artist/Pause/normal"] and g("play") == ["Song/Artist/Play/normal"], "only the button changes: the card has the new one (%s)" % g("play"))
ok(g("same-id-new-label") == ["Song/Artist/Resume/normal"], "only its label changes (%s)" % g("same-id-new-label"))
ok(g("away-and-back") == ["Song/Artist/Resume/normal"], "the buttons go and come back at once: none is dead (%s)" % g("away-and-back"))
ok(g("icon", "icons") == ["/tmp/t36-icon.png"], "only the app icon changes (%s)" % g("icon", "icons"))
ok("t36-cover.png" in "".join(g("picture", "icons") or []), "only the picture changes (%s)" % g("picture", "icons"))
ok(g("held-back") == ["Song/Artist/Pause/normal"], "Do Not Disturb came on: the card that is up still follows (%s)" % g("held-back"))
ok(g("pressed", "told") == ["1 pause"] and g("pressed") == [], "a press reaches the sender (%s)" % g("pressed", "told"))
ok(g("answered-then-changed") == [] and g("answered-then-changed", "told") == [], "the player answers with another button: no card comes back (%s)" % g("answered-then-changed"))
ok(g("on-the-bar", "told") == ["bar Update/is ready"] and g("bar-icon", "told") == [] and g("bar-icon") == [], "on the bar: a new icon does not say the line again (%s)" % g("bar-icon", "told"))
ok(g("bar-buttons") == ["Update/is ready/Restart now/normal"] and g("bar-pressed", "told") == ["2 go"], "it gets a button: now it is a card, and that works (%s, %s)" % (g("bar-buttons"), g("bar-pressed", "told")))

g = reader(rule)
ok(g("up") == ["Downloading/1%/Stop/normal"], "a download is up (%s)" % g("up"))
ok(g("closed-ticks") == [] and g("closed-ticks", "opened") == 1 and g("closed-ticks", "inbox") == ["1:Downloading/4%"], "closed by the person: it stays away, the inbox entry goes on (%s)" % g("closed-ticks", "inbox"))
ok(g("closed-renamed") == [] and g("closed-renamed", "inbox") == ["1:Finished/a.iso"], "under a new name too (%s)" % g("closed-renamed", "inbox"))
ok(g("closed-urgent") == ["Failed/disk full/Stop/critical"], "it turns urgent: it is back (%s)" % g("closed-urgent"))
ok(g("closed-urgent-ticks") == [], "closed again: urgent as it was, it stays away (%s)" % g("closed-urgent-ticks"))
ok(g("urgent-anew") == ["Failed/again/Stop/critical"], "calm for a while, then urgent anew: back (%s)" % g("urgent-anew"))
ok(len(g("t-up") or []) == 1 and g("t-left") == [], "another one leaves by itself after its time (%s)" % g("t-left"))
ok(g("t-ticks") == [] and g("t-ticks", "opened") == g("t-up", "opened") and "2:Copying/4%" in g("t-ticks", "inbox"), "it ticks on: no card, the inbox entry goes on (%s)" % g("t-ticks", "inbox"))
ok(g("t-new-words") == ["Copied/all of it/Open/normal"], "new words: it comes back (%s)" % g("t-new-words"))
ok(g("t-left-again") == [] and g("t-same-words") == [], "and leaves; another body alone does not bring it (%s)" % g("t-same-words"))
ok(len(g("t-percent") or []) == 1 and g("t-new-percent") == [], "nor does another percentage in the summary (%s)" % g("t-new-percent"))
ok(g("t-urgent") == ["Uploading 3%/x/Stop/critical"], "turned urgent: back (%s)" % g("t-urgent"))
ok(g("bar", "told") == ["bar Volume/10%", "bar Volume/20%"] and g("bar") == [], "an everyday one on the bar is told every time (%s)" % g("bar", "told"))
finish()
