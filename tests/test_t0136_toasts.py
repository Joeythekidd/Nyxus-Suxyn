#!/usr/bin/env python3
"""T-0136 (PRP-0177): a notification its sender REPLACES (countdown, download, volume) is shown again, and it is told
from another one of the same app and name by the server's id: its card, its text, its buttons, its reply.

The real Toasts and Sys on a private session bus, fed by real org.freedesktop.Notifications.Notify calls with
replaces_id. Run: python3 tests/test_t0136_toasts.py   (exit 0 = PASS)
"""
import pathlib, sys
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
    property var heard: []
    Connections {
        target: Prefs
        function onStageNote(app, title, body) { root.heard.push("note:" + title + "/" + body); }
        function onStageNoteGone(title) { root.heard.push("gone:" + title); }
    }
    // the live cards of both piles, as "summary/body/buttons/urgency"
    function cards() {
        var out = [], piles = [toasts.cornerPile, toasts.heroPile];
        for (var p = 0; p < piles.length; p++)
            for (var i = 0; i < piles[p].count; i++) {
                var c = piles[p].goneAt(i) ? null : piles[p].cardAt(i);
                if (c) out.push(c.summary + "/" + c.body + "/" + c.actions.length + "/" + c.urgency);
            }
        return out;
    }
    function say(step) {
        console.log("T0136 " + JSON.stringify({ step: step, cards: root.cards(), heard: root.heard }));
        root.heard = [];
    }
    function clear() { toasts.cornerPile.closeAllCards(); toasts.heroPile.closeAllCards(); }
    Process { id: tool }
    function send(app, replaces, summary, body, actions, hints) {
        tool.command = ["@GDBUS@", "call", "--session", "--dest", "org.freedesktop.Notifications", "--object-path",
                        "/org/freedesktop/Notifications", "--method", "org.freedesktop.Notifications.Notify",
                        app, String(replaces), "", summary, body, actions || "[]", hints || "{}", "60000"];
        tool.running = true;
    }
    property int at: 0
    property var plan: [
        // id 1: a download with a button (a hero card)
        [2000, function () { root.send("Store", 0, "Download", "10%", "['stop', 'Stop']"); }],
        [900,  function () { root.say("first"); root.send("Store", 1, "Download", "50%", "['stop', 'Stop']"); }],
        [900,  function () { root.say("replaced"); root.send("Store", 1, "Download", "100%", "['open', 'Open', 'show', 'Show']"); }],
        [900,  function () { root.say("new-buttons"); root.clear(); }],
        [900,  function () { root.say("closed"); root.send("Store", 1, "Download", "checked", "['open', 'Open']"); }],
        [900,  function () { root.say("after-close"); root.clear(); }],
        // id 2: a countdown with nothing to press (the bar's line)
        [900,  function () { root.say("quiet"); root.send("Power", 0, "Restarting", "in 10"); }],
        [900,  function () { root.say("bar-first"); root.send("Power", 2, "Restarting", "in 9"); }],
        [900,  function () { root.say("bar-replaced"); root.send("Power", 2, "Restarting", "now", "[]", "{'urgency': <byte 2>}"); }],
        [900,  function () { root.say("bar-urgent"); root.send("Power", 2, "Cancelled", "nothing restarts", "[]", "{'urgency': <byte 2>}"); }],
        [900,  function () { root.say("renamed"); root.clear(); }],
        // id 3: an app the person has muted says nothing, replaced or not
        [900,  function () { Sys.setAppNotifyRule("Muted", "allow", false); root.send("Muted", 0, "Sync", "1"); }],
        [900,  function () { root.send("Muted", 3, "Sync", "2"); }],
        [900,  function () { root.say("muted"); }],
        [200,  function () { Qt.quit(); }]
    ]
    Timer {
        id: tick
        interval: root.plan[0][0]; running: true
        onTriggered: {
            var f = root.plan[root.at][1]; root.at++;
            f();
            if (root.at < root.plan.length) { tick.interval = root.plan[root.at][0]; tick.restart(); }
        }
    }
}
'''

ok, finish = checker("test_t0136_toasts")
out, errs, log = run(ENTRY, settings={"toast_seconds": 30})
if out is None:
    ok(False, "the real run could not start: %s" % errs)
    finish()
ok(errs == "", "Toasts and Sys run with no QML error %s" % errs)
g = lambda step, key="cards": (out.get(step) or {}).get(key)
ok(g("first") == ["Download/10%/1/normal"], "a notification with a button is a card (%s)" % g("first"))
ok(g("replaced") == ["Download/50%/1/normal"], "replaced: the SAME one card now says 50%% (%s)" % g("replaced"))
ok(g("new-buttons") == ["Download/100%/2/normal"], "replaced with other buttons: the card has them (%s)" % g("new-buttons"))
ok(g("closed") == [], "the card was closed by hand (%s)" % g("closed"))
ok(g("after-close") == [], "the next replacement does not bring it up again (%s; the rule: test_t0136_toast_rule.py)" % g("after-close"))
ok(g("bar-first", "heard") == ["note:Restarting/in 10"] and g("bar-first") == [], "a plain one goes to the bar (%s)" % out.get("bar-first"))
ok(g("bar-replaced", "heard") == ["note:Restarting/in 9"] and g("bar-replaced") == [], "replaced: the bar says it again (%s)" % out.get("bar-replaced"))
ok(g("bar-urgent") == ["Restarting/now/0/critical"], "replaced as urgent: a critical card (%s)" % g("bar-urgent"))
ok(g("renamed") == ["Cancelled/nothing restarts/0/critical"], "replaced under a new name: one card, the new one (%s)" % g("renamed"))
ok(g("muted") == [] and g("muted", "heard") == [], "a muted app stays muted when it replaces (%s)" % out.get("muted"))

# ---------------------------------------------------------------- two of one app under one name
TWINS = r'''
import Quickshell
import Quickshell.Io
import QtQuick
ShellRoot {
    id: root
    Bar { screen: Quickshell.screens[0] }
    Toasts { id: toasts }
    property var told: []       // what the senders heard back: "ActionInvoked <id> <action>", "NotificationReplied <id> <text>"
    Process {
        running: true
        command: ["@GDBUS@", "monitor", "--session", "--dest", "org.freedesktop.Notifications"]
        stdout: SplitParser {
            onRead: function (l) {
                var m = l.match(/(ActionInvoked|NotificationReplied) \(uint32 (\d+), '([^']*)'/);
                if (m) root.told.push(m[1] + " " + m[2] + " " + m[3]);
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
    function card(body) { var l = root.live().filter(function (x) { return x.card.body === body; }); return l.length === 1 ? l[0] : null; }
    function say(step) {
        console.log("T0136 " + JSON.stringify({ step: step, told: root.told, cards: root.live().map(function (x) {
            return x.card.body + "/" + x.card.actions.map(function (a) { return a.text; }).join("+") + "/" + x.card.urgency; }) }));
        root.told = [];
    }
    function press(body, n) { var c = root.card(body); if (c) c.card.actions[n].invoke(); }
    function clear() { toasts.cornerPile.closeAllCards(); toasts.heroPile.closeAllCards(); }
    Process { id: tool }
    // calls: [[replaces, summary, body, actions, hints]], sent one after the other. `resident`: a press does not end
    // them, so the sender can go on replacing them
    function send(calls) {
        tool.command = ["sh", "-c", calls.map(function (c) {
            return ["@GDBUS@", "call", "--session", "--dest", "org.freedesktop.Notifications", "--object-path", "/org/freedesktop/Notifications",
                    "--method", "org.freedesktop.Notifications.Notify", "Web", String(c[0]), "", c[1], c[2], c[3] || "[]", c[4] || "{'resident': <true>}", "60000"]
                .map(function (a) { return "'" + a.replace(/'/g, "'\\''") + "'"; }).join(" "); }).join("; ")];
        tool.running = true;
    }
    readonly property string stop: "['stop', 'Stop']"
    readonly property string urgent: "{'resident': <true>, 'urgency': <byte 2>}"
    readonly property string chat: "['default', 'Open', 'inline-reply', 'Reply']"
    property int at: 0
    property var plan: [
        // ids 1 and 2: two downloads
        [2500, function () { root.send([[0, "Downloading", "a.iso 10%", root.stop], [0, "Downloading", "b.zip 20%", root.stop]]); }],
        [1200, function () { root.say("two"); root.press("a.iso 10%", 0); }],
        [600,  function () { root.say("press-older"); root.send([[1, "Downloading", "a.iso 90%", root.stop]]); }],
        [1000, function () { root.say("older-replaced"); root.press("a.iso 90%", 0); }],
        [600,  function () { root.say("press-replaced"); root.press("b.zip 20%", 0); }],
        [600,  function () { root.say("press-newer"); root.send([[1, "Downloading", "a.iso done", "['open', 'Open', 'show', 'Show']"]]); }],
        [1000, function () { root.press("a.iso done", 1); }],
        [600,  function () { root.say("new-buttons"); var c = root.card("a.iso done"); c.pile.closeKey(c.key); }],
        // the older card was dismissed; the other is still up when the sender goes on, now urgent (else it stays away)
        [900,  function () { root.say("dismissed"); root.send([[1, "Downloading", "a.iso checked", root.stop, root.urgent]]); }],
        [1000, function () { root.say("back"); root.press("a.iso checked", 0); }],
        [600,  function () { root.say("press-back"); root.send([[2, "Downloading", "b.zip 99%", root.stop]]); }],
        [1000, function () { root.press("b.zip 99%", 0); }],
        [600,  function () { root.say("newer-replaced"); root.send([[1, "Finished", "a.iso", "['open', 'Open']"]]); }],
        [1000, function () { root.say("renamed"); root.clear(); }],
        // both dismissed, then the older one turns urgent: it alone comes back
        [900,  function () { root.send([[1, "Finished", "a.iso again", "['open', 'Open']", root.urgent]]); }],
        [1000, function () { root.press("a.iso again", 0); }],
        [600,  function () { root.say("after-both"); root.clear(); }],
        // ids 3, 4 and 5: three chats with the same person; the click on the card, and the typed reply
        [900,  function () { root.send([[0, "Ann", "at home?", root.chat], [0, "Ann", "at work?", root.chat], [0, "Ann", "on the way?", root.chat], [3, "Ann", "at home now?", root.chat]]); }],
        [1300, function () { root.say("chats"); root.card("at home now?").card.activated(); }],
        [900,  function () { root.say("click"); root.send([[4, "Ann", "work, last time", root.chat]]); }],
        [1000, function () { root.card("work, last time").card.replySent("yes"); }],
        [600,  function () { root.say("reply-older"); root.card("on the way?").card.replySent("no"); }],
        [900,  function () { root.say("reply-newer"); }],
        // ids 6 and 7: two plain ones on the bar, whose click is their only action; the older one is said last
        [100,  function () { root.send([[0, "Mail", "one", "['default', 'Open']"], [0, "Mail", "two", "['default', 'Open']"], [6, "Mail", "one more", "['default', 'Open']"]]); }],
        [1300, function () { Prefs.stageNoteTapped("Web", "Mail"); }],
        [600,  function () { root.say("bar"); }],
        // ids 8 and 9: the same with two urgent ones (the bar holds the newest)
        [100,  function () { root.send([[0, "Alarm", "one", "['default', 'Open']", "{'urgency': <byte 2>}"], [0, "Alarm", "two", "['default', 'Open']", "{'urgency': <byte 2>}"],
                                        [8, "Alarm", "one more", "['default', 'Open']", "{'urgency': <byte 2>}"]]); }],
        [1300, function () { root.say("urgent"); Prefs.stageNoteTapped("Web", "Alarm"); }],
        [600,  function () { root.say("urgent-bar"); }],
        [100,  function () { Qt.quit(); }]
    ]
    Timer {
        id: tick
        interval: root.plan[0][0]; running: true
        onTriggered: {
            var f = root.plan[root.at][1]; root.at++;
            try { f(); } catch (e) { console.log("T0136-THREW " + root.at + " " + e); }
            if (root.at < root.plan.length) { tick.interval = root.plan[root.at][0]; tick.restart(); }
        }
    }
}
'''
out, errs, log = run(TWINS, settings={"toast_seconds": 30}, seconds=90)
out = out or {}
threw = [line for line in log.split("\n") if "T0136-THREW" in line]
ok(errs == "" and threw == [], "two of one name: no QML error %s %s" % (errs, threw))
ok(g("two") == ["a.iso 10%/Stop/normal", "b.zip 20%/Stop/normal"], "two downloads of one name are two cards (%s)" % g("two"))
ok(g("press-older", "told") == ["ActionInvoked 1 stop"], "Stop on the older card stops the older download (%s)" % g("press-older", "told"))
ok(g("older-replaced") == ["a.iso 90%/Stop/normal", "b.zip 20%/Stop/normal"], "replacing the older one changes ITS card and leaves the other alone (%s)" % g("older-replaced"))
ok(g("press-replaced", "told") == ["ActionInvoked 1 stop"], "Stop on the replaced card still answers its own sender id (%s)" % g("press-replaced", "told"))
ok(g("press-newer", "told") == ["ActionInvoked 2 stop"], "and Stop on the other one answers the other (%s)" % g("press-newer", "told"))
ok(g("new-buttons", "told") == ["ActionInvoked 1 show"] and g("new-buttons") == ["a.iso done/Open+Show/normal", "b.zip 20%/Stop/normal"],
   "new buttons go to the right card and work (%s)" % out.get("new-buttons"))
ok(g("dismissed") == ["b.zip 20%/Stop/normal"], "the older card was dismissed by hand (%s)" % g("dismissed"))
ok(g("back") == ["b.zip 20%/Stop/normal", "a.iso checked/Stop/critical"], "replaced as urgent after that: it comes back as its own card, the other is not touched (%s)" % g("back"))
ok(g("press-back", "told") == ["ActionInvoked 1 stop"], "and its button is its own (%s)" % g("press-back", "told"))
ok(g("newer-replaced") == ["b.zip 99%/Stop/normal", "a.iso checked/Stop/critical"] and g("newer-replaced", "told") == ["ActionInvoked 2 stop"],
   "the other one replaced, with the first one's card the newest: right card, right button (%s)" % out.get("newer-replaced"))
ok(g("renamed") == ["b.zip 99%/Stop/normal", "a.iso/Open/normal"], "a new name moves the right card (%s)" % g("renamed"))
ok(g("after-both") == ["a.iso again/Open/critical"] and g("after-both", "told") == ["ActionInvoked 1 open"], "both dismissed: only the replaced one comes back (%s)" % out.get("after-both"))
ok(sorted(c.split("/")[0] for c in g("chats") or []) == ["at home now?", "at work?", "on the way?"],
   "three chats with one person are three cards (%s)" % g("chats"))
ok(g("click", "told") == ["ActionInvoked 3 default"], "a click on the older card opens the older chat (%s)" % g("click", "told"))
ok(g("reply-older", "told") == ["NotificationReplied 4 yes"], "a reply typed on one card goes to that chat (%s)" % g("reply-older", "told"))
ok(g("reply-newer", "told") == ["NotificationReplied 5 no"], "and one typed on the other to the other (%s)" % g("reply-newer", "told"))
ok(g("bar", "told") == ["ActionInvoked 6 default"], "on the bar: a click answers the one that was said last, not the newest of that name (%s)" % out.get("bar"))
ok(g("urgent") == ["one more//critical", "two//critical"] and g("urgent-bar", "told") == ["ActionInvoked 9 default"],
   "urgent ones: both cards are right, and the bar's click answers the one it is showing (%s, %s)" % (g("urgent"), g("urgent-bar", "told")))
finish()
