#!/usr/bin/env python3
"""P1-T8 (T-0030): the bottom bar's live stage.

The middle slot of the bottom bar (NOW PLAYING, or the clock) takes a hardware reading (volume, brightness, a lock key,
the power mode: about 2 s) or an everyday notification (about 4.5 s) in place of a floating card, then gives the slot
back. A notification with buttons, an urgent one, a reminder, or anything that arrives while no bar can be seen
(fullscreen, a television, the switch off) is still a card.

  1. The switch: the saved key bar_live_stage (default on; read by the Bar), its row on Settings > Notifications, its
     reset key and its search-index entry.
  2. The frozen bar: the window's size and reserved zone, the slot's height and place are what they were; only
     Bar.qml of the Bar* files carries the stage.
  3. The real thing, run: the real Bar, Osd and Toasts are loaded headless (cage) and driven through their own doors.
     Every routing rule above is read back from the running objects, with the timings.
  4. The same run with the switch off: everything is a card again.
  5. REAL notifications (cycle 2): the same objects on a private session bus (no service activation), sent as real
     org.freedesktop.Notifications.Notify calls (gdbus). One with buttons and one with an inline reply must be cards WITH their buttons; a plain one and one
     whose only action is its click go to the bar; an urgent one is a card. Cycle 1 decided inside Sys.notified, where
     the server object cannot be found yet, so every one of these went to the bar; the run also records that fact.

Run: PYTHONDONTWRITEBYTECODE=1 python3 tests/test_p1t8_bar_live_stage.py     (exit 0 = PASS)
 or: bash scripts/run-tests.sh -k test_p1t8                                  (the repo's own runner; cycle 3 made this one pass)
"""
import json, os, pathlib, re, shutil, subprocess, sys, tempfile, threading

repo = pathlib.Path(__file__).resolve().parent.parent
qs = repo / "quickshell"
bad = 0
def ok(cond, msg):
    global bad
    print(("PASS " if cond else "FAIL ") + msg)
    if not cond: bad += 1
def read(p): return (repo / p).read_text(encoding="utf-8")
def code(text): return re.sub(r"//[^\n]*", "", text)

prefs, bar, osd, toasts = (code(read("quickshell/%s.qml" % n)) for n in ("Prefs", "Bar", "Osd", "Toasts"))
page, index = read("quickshell/SetPageNotifications.qml"), read("quickshell/SettingsIndex.qml")

# ---------------------------------------------------------------- 1. the switch
ok(re.search(r'readonly property bool liveStageOn:\s*SettingsStore\.boolValue\("bar_live_stage", true\)', bar) is not None,
   "the Bar reads the saved key bar_live_stage (the one the Settings row writes), and it ships ON")
ok(re.search(r"readonly property bool stageLive:\s*Object\.keys\(prefs\._stageScreens\)\.length > 0", prefs) is not None
   and "SettingsStore" not in prefs,
   "Prefs.stageLive is true only while a bar has reported itself; Prefs still never names SettingsStore")
row = re.search(r'SetRow \{[^{}]*title: qsTr\("Show live alerts in bottom bar"\).*?SetSwitch \{(.*?)\}\s*\}', page, re.S)
ok(row is not None and "page.liveStageOn" in row.group(1) and 'SettingsStore.setValue("bar_live_stage", v)' in row.group(1)
   and 'liveStageOn: SettingsStore.boolValue("bar_live_stage", true)' in page,
   "Settings > Notifications has the row 'Show live alerts in bottom bar' and its switch writes bar_live_stage")
keys = re.search(r"SetResetRow \{.*?keys: \[(.*?)\]", page, re.S)
ok(keys is not None and '"bar_live_stage"' in keys.group(1), "the page's reset puts bar_live_stage back too")
ok('qsTranslate("SetPageNotifications", "Show live alerts in bottom bar")' in index, "the row is in the Settings search index")
for lang in ("es", "fr"):
    tsv = read("quickshell/i18n/%s.tsv" % lang)
    ok("Show live alerts in bottom bar\t" in tsv and "\nVOLUME\t" in tsv and "\nBRIGHTNESS\t" in tsv,
       "%s: the switch and the stage's labels are translated" % lang)

# ---------------------------------------------------------------- 2. the frozen bar
ok("implicitHeight: Theme.chromeH + bar.dissolveH + bar.captionAir" in bar and "exclusiveZone: Theme.chromeH" in bar
   and "anchors { left: true; right: true; bottom: true }" in bar, "the bar window's height, reserved zone and edges are what they were")
mid = bar[bar.index("id: midClock"):]
ok(re.search(r"horizontalCenter: parent\.horizontalCenter\s*bottom: parent\.bottom\s*bottomMargin: 18", mid) is not None
   and re.search(r"\n\s*height: 44\n", mid[:mid.index("id: midClockCol")]) is not None,
   "the middle slot is where it was: centred, 18 px up, 44 px tall")
others = [p.name for p in sorted(qs.glob("Bar*.qml")) if p.name != "Bar.qml" and re.search(r"stage(Osd|Note|Live|Up)", p.read_text(encoding="utf-8"))]
ok(others == [], "no other Bar* file knows about the stage (glass, seam, tiles untouched): %s" % others)
ok(re.search(r"id: midStageLabel.*?font: midNoticeLabel\.font\s*color: midClock\.stageIsAlarm \? Theme\.swKeepDanger : midNoticeLabel\.color", bar, re.S) is not None
   and re.search(r"id: midStageLine.*?font: midNoticeLine\.font\s*color: midNoticeLine\.color", bar, re.S) is not None
   and re.search(r"id: midStageRow.*?height: midNoticeLine\.height", bar, re.S) is not None
   and re.search(r"id: midStage\b.*?spacing: midNotice\.spacing", bar, re.S) is not None,
   "the stage is set in NOW PLAYING's own two lines (same fonts, colours, spacing; the hairline's row is as tall as the line)")
ok(re.search(r"id: midStageRule.*?width: 132\s*height: 1\b.*?id: midStageFill\s*height: 1\b", bar, re.S) is not None
   and re.search(r"id: midStageFill.*?color: Theme\.swKeep\b", bar, re.S) is not None,
   "the level is a 1 px rule, lit in the bar's own white as far as the level")
ok(re.search(r"Reflection \{\s*visible: bar\.barMirrors && midStage\.visible.*?strength: midStage\.opacity", bar, re.S) is not None,
   "the stage has the slot's mirrored fall, and it fades with it")
ok(re.search(r"readonly property bool stageCovered:.*?\(bar\._stageTop\.fullscreen & 2\) !== 0", bar, re.S) is not None
   and re.search(r"readonly property bool stageSeen:\s*bar\.liveStageOn && bar\.visible && !bar\.stageCovered && bar\.stageFocused", bar) is not None,
   "a bar reports itself only with the switch on, shown, on the focused screen, with no fullscreen window over it")
# T-0050 (F-D5-07): "while the tape is" now also asks that the recorder has reported itself (its state names its folder),
# so an image without the recorder does not offer it. The answer is a property of the bar, bound at start (TapeState reads
# its file in the background). tests/test_t0050_static.py and _live.py run the menu both ways.
ok(re.search(r"readonly property bool tapeReported: typeof TapeState !== \"undefined\" && TapeState\.keepsDir\.length > 0\n", bar) is not None
   and re.search(r"const tape = bar\.tapeReported \? TapeState : null;", bar) is not None
   and "TapeState.armed" not in bar and "tape.armed" in bar,
   "the Now-playing menu's tape rows are there only while the tape is (it no longer throws without TapeState)")

# ---------------------------------------------------------------- 2b. which notifications the bar may take (run in node)
def fn(src, name):
    i = src.index("    function %s(" % name); j = src.index("\n    }\n", i) + 6
    return src[i:j]
raw_toasts = read("quickshell/Toasts.qml")
node = shutil.which("node")
if not node:
    ok(False, "node is not installed: the notification rules could not be run")
else:
    js = ("const NotificationUrgency = { Low: 0, Normal: 1, Critical: 2 };\nconst Prefs = { stageLive: true };\nlet N = null;\n"
          "const root = { _lookup: function () { return N; } };\n"
          + "".join("root.%s = %s;\n" % (n, re.sub(r"^\s*function \w+", "function", fn(raw_toasts, n).strip())) for n in ("hasButtons", "canReply", "stageMay", "stagePassive"))
          + r"""
const out = {};
// stagePassive(summary, appName, server): asked one turn after the arrival. server = an app sent it.
function t(name, n, server, live) { N = n; Prefs.stageLive = live !== false; out[name] = root.stagePassive("s", "a", server !== false); }
t("plain", { urgency: 1, actions: [] });
t("own-notice", null, false);
t("default-only", { urgency: 1, actions: [{ identifier: "default", text: "Open" }] });
t("low", { urgency: 0, actions: null });
t("button", { urgency: 1, actions: [{ identifier: "default", text: "Open" }, { identifier: "report", text: "View report" }] });
t("critical", { urgency: 2, actions: [] });
t("reply", { urgency: 1, actions: [], hasInlineReply: true });
t("unreadable-app-notification", null, true);
t("not-live-any-more", { urgency: 1, actions: [] }, true, false);
t("broken-actions", { urgency: 1, get actions() { throw new Error("gone"); } });
// _fromServer(appName): asked inside the signal. Sys writes a history record for a server arrival, none for its own notice.
const Sys = { notifHistory: [] };
root._histTs = -1; root._histLen = -1;
root._fromServer = FROMSERVER;
const T0 = Date.now();
out["fs:no-history"] = root._fromServer("A");
Sys.notifHistory = [{ app: "A", ts: T0 }]; out["fs:new-record-for-this-app"] = root._fromServer("A");
out["fs:no-new-record"] = root._fromServer("A");
Sys.notifHistory = [{ app: "B", ts: T0 + 1 }].concat(Sys.notifHistory); out["fs:new-record-other-app"] = root._fromServer("A");
Sys.notifHistory = [{ app: "A", ts: T0 - 60000 }].concat(Sys.notifHistory); out["fs:old-record"] = root._fromServer("A");
Sys.notifHistory = [{ app: "A", ts: T0 + 2 }].concat(Sys.notifHistory); out["fs:new-record-again"] = root._fromServer("A");
// stageMay(rid, own): settled inside the signal
function m(name, rid, own, live) { Prefs.stageLive = live !== false; out[name] = root.stageMay(rid, own); }
m("may:plain", "", null);
m("may:reminder", "rem-7", null);
m("may:own-buttons", "", { id: "act:1" });
m("may:not-live", "", null, false);
console.log(JSON.stringify(out));
""")
    js = js.replace("FROMSERVER", re.sub(r"^\s*function \w+", "function", fn(raw_toasts, "_fromServer").strip()))
    r = subprocess.run([node, "-e", js], capture_output=True, text=True)
    try: got = json.loads(r.stdout)
    except Exception: got = {}
    ok(r.returncode == 0 and got != {}, "Toasts.stageMay / stagePassive / hasButtons run as written %s" % r.stderr[-300:])
    want_bar = ["plain", "own-notice", "default-only", "low", "may:plain"]
    want_card = ["button", "critical", "reply", "unreadable-app-notification", "not-live-any-more", "broken-actions",
                 "may:reminder", "may:own-buttons", "may:not-live"]
    not_server = ["fs:no-history", "fs:no-new-record", "fs:new-record-other-app", "fs:old-record"]
    ok(got.get("fs:new-record-for-this-app") is True and got.get("fs:new-record-again") is True and all(got.get(k) is False for k in not_server),
       "an arrival counts as an app's only when Sys has just written a history record for that app (%s)" % {k: got.get(k) for k in got if k.startswith("fs:")})
    ok(all(got.get(k) is True for k in want_bar), "to the bar: a plain one, the shell's own notice, one whose only action is its click, a low one (%s)"
       % {k: got.get(k) for k in want_bar})
    ok(all(got.get(k) is False for k in want_card),
       "a card: a button, urgent, a reply, an APP notification whose object cannot be found (never guessed at), the bar gone meanwhile, unreadable actions, a reminder, own buttons, stage not live (%s)"
       % {k: got.get(k) for k in want_card})
ok(re.search(r"if \(rid !== \"\"\) \{\s*root\._staged = null;\s*root\.place\(card\);\s*return;\s*\}\s*root\._waiting = root\._waiting\.concat\(\[\{ card: card, server: server, may: root\.stageMay\(rid, own\), crit: false \}\]\);\s*decideLater\.restart\(\);", toasts) is not None
   and re.search(r"Timer \{ id: decideLater; interval: 0; repeat: false; onTriggered: root\._decide\(\) \}", toasts) is not None
   and re.search(r"if \(!w\[i\]\.crit && w\[i\]\.may && root\.stagePassive\(c\.summary, c\.appName, w\[i\]\.server\)\) \{\s*root\._staged = [^\n]*\n\s*Prefs\.stageNote\(c\.appName, c\.summary, c\.body\);\s*\} else \{\s*root\._staged = null;\s*var at = root\.place\(c\);", toasts) is not None,
   "Toasts settles what it can inside the signal and decides the rest ONE TURN LATER (the server object is not findable inside it); bar or card, never both")
# What _fromServer leans on, in Sys.qml (not this task's file, so it is pinned here): a server arrival gets its history
# record before anything can return and before `notified` goes out; the shell's own notice (announce) gets none.
sysq = code(read("quickshell/Sys.qml"))
_a = sysq.index("onNotification: function (n) {"); _h = sysq.find("sys.recordHistory(n);", _a); _e = sysq.index("sys.notified(s, b, a);", _a)
_k = sysq.index("function announce(summary, body, appName"); _l = sysq.index("sys.notified(", _k)
ok(_a < _h < _e and "return" not in sysq[_a:_h] and "recordHistory" not in sysq[_k:_l]
   and re.search(r"sys\.notified\(s, b, a\);\s*if \(crit\)\s*sys\.urgent\(s, b, a\);", sysq) is not None,
   "Sys: a server arrival is written to history before it is announced (and nothing returns before that), its own notices are not; urgent follows notified in the same breath")
ok(re.search(r"function _noteClock\(\) \{\s*if \(noteUp && !osdUp && !midClockHover\.hovered\)\s*noteLife\.restart\(\);\s*else\s*noteLife\.stop\(\);", bar) is not None
   and re.search(r"id: midClockHover;[^}]*onHoveredChanged: midClock\._noteClock\(\)", bar) is not None
   and re.search(r"id: osdLife; interval: 2000;", bar) is not None and re.search(r"id: noteLife; interval: 4500;", bar) is not None,
   "a reading stays 2 s, a notification 4.5 s, and its clock stops while the pointer is on the slot")
ok(re.search(r"if \(midClock\.stageUp\) \{\s*if \(!midClock\.stageIsOsd\) \{\s*Prefs\.stageNoteTapped\(midClock\.noteKeyApp, midClock\.noteKeyTitle\);\s*midClock\.noteUp = false;\s*\}\s*return;", bar) is not None
   and re.search(r"function onStageNoteTapped\(app, title\) \{\s*var act = root\.defaultFor\(root\._lookup\(title, app\)\);\s*if \(act\)\s*stack\.invoke\(act\);\s*else\s*Bus\.openFlyoutAt\(\"notifications\"\);", toasts) is not None,
   "a click on a notification in the slot does what clicking its card did, or opens the notification panel; it does not pause the music")
ok(re.search(r"function onPowerProfileChanged\(\) \{\s*if \(!root\.micArmed \|\| !Prefs\.stageLive\)\s*return;", osd) is not None,
   "a power-mode change is said on the stage only (it never had a card and still has none)")

# ---------------------------------------------------------------- 3 + 4. the real thing, run
ENTRY = r'''
import Quickshell
import Quickshell.Io
import QtQuick
ShellRoot {
    id: root
    Bar { id: bar0; screen: Quickshell.screens[0] }
    Osd { id: osd }
    Toasts { id: toasts }
    property var heard: []
    property string extra: ""
    // how many toast cards are up: the corner pile's and the hero pile's (T-0043) together
    function cards() { return toasts.cornerPile.count + toasts.heroPile.count; }
    function crit() {
        var piles = [toasts.cornerPile, toasts.heroPile], n = 0;
        for (var p = 0; p < piles.length; p++)
            for (var i = 0; i < piles[p].count; i++) { var c = piles[p].cardAt(i); if (c && c.urgency === "critical") n++; }
        return n;
    }
    Connections {
        target: Sys
        // the fact cycle 1 missed: INSIDE the signal the server object is not findable yet
        function onNotified(summary, body, appName) { root.extra += (toasts._lookup(summary, appName) === null ? "N" : "F"); }
    }
    Connections {
        target: Prefs
        function onStageOsd(label, text, level) { root.heard.push("osd"); }
        function onStageNote(app, title, body) { root.heard.push("note"); }
        function onStageNoteGone(title) { root.heard.push("gone"); }
    }
    function say(step) {
        console.log("P1T8 " + JSON.stringify({ step: step, face: bar0.stageFace, words: bar0.stageWords,
            level: Math.round(bar0.stageLevel * 100) / 100, live: Prefs.stageLive, seen: bar0.stageSeen,
            card: osd.shown, toast: toasts.visible || toasts.heroWindow.visible, cards: root.cards(), hero: toasts.heroPile.count, crit: root.crit(), heard: root.heard.join(","), extra: root.extra }));
        root.extra = "";
        root.heard = [];
    }
    function bright(v) { osd.bright = v; osd.brightKnown = true; osd.flash("brightness"); }
    function note() { Sys.notified("Backup finished", "All 1,204 files are safe", "Backups"); }
    // [wait before it in ms, what to do]
    property var plan: [
        [1500, function () { root.say("start"); root.bright(0.62); }],
        [400,  function () { root.say("bright"); }],
        [2300, function () { root.say("bright+2.7s"); osd.showCaps(true); }],
        [400,  function () { root.say("caps"); }],
        [2300, function () { root.note(); }],
        [400,  function () { root.say("note"); root.bright(0.3); }],
        [400,  function () { root.say("note,then-bright"); }],
        [2200, function () { root.say("bright-over"); }],
        [3000, function () { root.say("note+3s"); }],
        [2600, function () { root.say("note-over");
                             Sys.notified("Battery critically low", "5% left", "Power"); Sys.urgent("Battery critically low", "5% left", "Power"); }],
        [400,  function () { root.say("urgent"); Sys.notified("Disk almost full", "2% left", "Disks"); }],
        [400,  function () { root.say("staged"); Sys.urgent("Disk almost full", "2% left", "Disks"); }],
        [300,  function () { root.say("late-urgent"); toasts.cornerPile.closeAllCards(); toasts.heroPile.closeAllCards(); }],
        [900,  function () { root.say("answered"); }],
        [300,  function () { Prefs.stageSet(bar0._stageName, false); root.say("bar-unseen"); root.bright(0.5); root.note(); }],
        [400,  function () { root.say("unseen:bright+note"); }],
        [200,  function () { Qt.quit(); }]
    ]
    property int at: 0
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

# The same root, a different plan: REAL notifications over a private session bus.
BUS_PLAN = r'''
    // org.freedesktop.Notifications.Notify(app, replaces, icon, summary, body, actions, hints, timeout), sent with gdbus
    function notify(app, summary, body, actions, hints) {
        return ["@GDBUS@", "call", "--session", "--dest", "org.freedesktop.Notifications", "--object-path", "/org/freedesktop/Notifications",
                "--method", "org.freedesktop.Notifications.Notify", app, "0", "", summary, body, actions, hints, "8000"];
    }
    Process { id: nPlain;   command: root.notify("Backups", "Backup finished", "All 1,204 files are safe", "[]", "{}") }
    Process { id: nDefault; command: root.notify("Mail", "New mail", "From Sam", "['default', 'Open']", "{}") }
    Process { id: nButtons; command: root.notify("Crash helper", "Files crashed", "A report is ready", "['report', 'View report', 'dismiss', 'Dismiss']", "{}") }
    Process { id: nReply;   command: root.notify("Chat", "Sam", "Lunch?", "['inline-reply', 'Reply']", "{}") }
    Process { id: nCrit;    command: root.notify("Power", "Battery critically low", "5% left", "[]", "{'urgency': <byte 2>}") }
    property var plan: [
        [2500, function () { root.say("start"); nPlain.running = true; }],
        [900,  function () { root.say("plain"); nDefault.running = true; }],
        [900,  function () { root.say("default-only"); nButtons.running = true; }],
        [900,  function () { var r = toasts.resolve("Files crashed", "Crash helper", "");
                             root.extra += " buttons=" + (r.acts ? r.acts.length : -1); root.say("buttons"); nReply.running = true; }],
        [900,  function () { var r = toasts.resolve("Sam", "Chat", "");
                             root.extra += " reply=" + (r.canReply === true); root.say("reply"); Sys.announce("Screenshot saved", "In Pictures", "Screenshots"); }],
        [500,  function () { root.say("own-notice"); nCrit.running = true; }],
        [900,  function () { root.say("critical"); }],
        [200,  function () { Qt.quit(); }]
    ]
'''
_i, _j = ENTRY.index("    // [wait before it in ms, what to do]"), ENTRY.index("    property int at: 0")
ENTRY_BUS = ENTRY[:_i] + BUS_PLAN + ENTRY[_j:]
# a session bus that starts NOTHING by itself (no service directories), reachable only inside the run's own folder
BUS_CONF = """<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN" "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
<busconfig><type>session</type><listen>unix:dir=%s</listen><auth>EXTERNAL</auth>
<policy context="default"><allow send_destination="*" eavesdrop="true"/><allow eavesdrop="true"/><allow own="*"/></policy></busconfig>
"""

# Cycle 3. scripts/run-tests.sh puts stand-ins first on PATH for every system tool a test must not reach (qs and gdbus among them); each prints
# "TRIPWIRE" and exits 97. Cycles 1 and 2 took qs and gdbus with shutil.which and so, under the runner, ran the stand-ins: no readings, FAIL (25).
# This test has to run the REAL shell and send REAL notifications, so real() gives a tool's full path and steps past a stand-in. It is used for the
# tools of the sealed run below and nothing else: own HOME and runtime folder, a private session bus that starts nothing, no system bus. PATH is
# handed to that run untouched, so every other stand-in (sudo, pkexec, systemctl, hyprctl, nmcli, ...) is still what the shell under test gets.
def real(tool):
    for d in os.environ.get("PATH", "/usr/bin").split(os.pathsep):
        p = os.path.join(d or ".", tool)
        try:
            if os.path.isfile(p) and os.access(p, os.X_OK) and b"TRIPWIRE" not in open(p, "rb").read(256): return p
        except OSError: pass
    return None

def run(settings, entry=None, bus=False):
    at = {tool: real(tool) for tool in ("cage", "qs") + (("dbus-run-session", "gdbus") if bus else ())}
    for tool in at:
        if not at[tool]: return None, "%s is not installed" % tool
    work = pathlib.Path(tempfile.mkdtemp(prefix="p1t8-"))
    try:
        tree = work / "tree"
        shutil.copytree(qs, tree, ignore=shutil.ignore_patterns("__pycache__", "*.bak*", ".git"))
        (tree / "zz_p1t8.qml").write_text((entry or ENTRY).replace('"@GDBUS@"', json.dumps(at.get("gdbus", ""))), encoding="utf-8")
        home, rt = work / "h", work / "r"
        (home / ".config/nyxus").mkdir(parents=True); rt.mkdir(mode=0o700)
        (home / ".config/nyxus/settings.json").write_text(json.dumps(dict({"schema_version": 5}, **settings)))
        # The run must not hear THIS machine's screen: Osd follows the real backlight (udevadm monitor, then nyxus-brightness get), so a real
        # change during the run (the idle dim, a brightness key) put a real BRIGHTNESS reading on the stage and gave the waiting notification a
        # fresh 4.5 s: two FAILs, seen once under the runner and reproduced with a made-up backlight event. Silent stand-ins for those two tools,
        # first on this run's PATH only: with no backlight found, Osd starts no monitor. The test's own readings do not use them (they set osd.bright).
        (work / "bin").mkdir()
        for tool in ("nyxus-brightness", "udevadm"):
            (work / "bin" / tool).write_text("#!/bin/sh\nexit 0\n"); (work / "bin" / tool).chmod(0o755)
        env = {"LANG": "C.UTF-8", "PATH": "%s%s%s" % (work / "bin", os.pathsep, os.environ.get("PATH", "/usr/bin")), "HOME": str(home), "XDG_RUNTIME_DIR": str(rt),
               "PYTHONDONTWRITEBYTECODE": "1", "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/p1t8-system-bus",
               "NYXUS_LOOK_SOCK": str(work / "no-look.sock"), "NYXUS_LOOK_FILE": str(work / "no-look-state" / "look"),   # PRP-0102
               "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent/p1t8-bus", "WLR_BACKENDS": "headless",
               "WLR_LIBINPUT_NO_DEVICES": "1", "WLR_RENDERER": "pixman", "QT_QPA_PLATFORM": "wayland"}
        cmd = ["timeout", "-k", "5", "60", at["cage"], "--", at["qs"], "-p", str(tree / "zz_p1t8.qml")]
        if bus:
            (work / "bus").mkdir(mode=0o700); (work / "bus.conf").write_text(BUS_CONF % (work / "bus"))
            del env["DBUS_SESSION_BUS_ADDRESS"]
            cmd = [at["dbus-run-session"], "--config-file", str(work / "bus.conf"), "--"] + cmd
        r = subprocess.run(cmd, env=env, capture_output=True, text=True)
        log = re.sub(r"\x1b\[[0-9;]*m", "", r.stdout + r.stderr)
        if os.environ.get("P1T8_LOG"):          # keep the run's full log for a reader: P1T8_LOG=/some/prefix
            open("%s-%s%s.log" % (os.environ["P1T8_LOG"], "bus" if bus else "plain", "-off" if settings else ""), "w").write(log)
        out = {}
        for m in re.finditer(r"P1T8 (\{.*\})", log):
            d = json.loads(m.group(1)); out[d["step"]] = d
        errs = [l for l in log.split("\n") if re.search(r"(ReferenceError|TypeError|is not a type|is not defined|Cannot assign|Failed to load configuration)", l)
                and re.search(r"(Bar|Osd|Toasts|Prefs|zz_p1t8)\.qml", l)]
        return out, "\n".join(errs[:5])
    finally:
        shutil.rmtree(work, ignore_errors=True)

res = {}
def go(name, settings, entry=None, bus=False): res[name] = run(settings, entry, bus)
th = [threading.Thread(target=go, args=("on", {})), threading.Thread(target=go, args=("off", {"bar_live_stage": False})),
      threading.Thread(target=go, args=("bus", {}, ENTRY_BUS, True)), threading.Thread(target=go, args=("bus-off", {"bar_live_stage": False}, ENTRY_BUS, True))]
for t in th: t.start()
for t in th: t.join()

on, err = res["on"]
if on is None:
    ok(False, "the real run could not start: %s" % err)
else:
    ok(err == "", "the real Bar, Osd and Toasts load and run with no QML error in them %s" % err)
    def g(step, key): return (on.get(step) or {}).get(key)
    ok(len(on) == 15, "all 15 readings came back from the run (%d)" % len(on))
    ok(g("start", "seen") is True and g("start", "live") is True and g("start", "face") == "home",
       "a bar in view reports itself, so the stage is live; the slot starts at home")
    ok(g("bright", "face") == "osd" and g("bright", "words") == "BRIGHTNESS  ·  62%" and g("bright", "level") == 0.62
       and g("bright", "card") is False and g("bright", "heard") == "osd",
       "brightness 62%%: on the bar with its level, and NO floating card (%s)" % on.get("bright"))
    ok(g("bright+2.7s", "face") == "home", "2.7 s later the slot is home again (a reading stays about 2 s)")
    ok(g("caps", "face") == "osd" and g("caps", "words") == "KEYBOARD: Caps Lock on" and g("caps", "level") == -1 and g("caps", "card") is False,
       "Caps Lock: on the bar as words, no level, no card (%s)" % g("caps", "words"))
    ok(g("note", "face") == "note" and g("note", "words") == "BACKUPS: Backup finished  —  All 1,204 files are safe"
       and g("note", "toast") is False and g("note", "heard") == "note",
       "an everyday notification: on the bar as APP: title — body, and NO card (%s)" % g("note", "words"))
    ok(g("note,then-bright", "face") == "osd" and g("note,then-bright", "level") == 0.3,
       "a reading outranks a notification: brightness takes the slot while the notification waits")
    ok(g("bright-over", "face") == "note" and g("bright-over", "words", ) == g("note", "words"),
       "when the reading is over the notification is back")
    ok(g("note+3s", "face") == "note" and g("note-over", "face") == "home",
       "the notification then gets its own time again (still up 3 s on, home again 2.6 s after that)")
    # T-0043 changed what the bar does with an urgent one: it is still never an everyday line there (no stageNote is sent), but while its
    # card waits the slot holds it as the critical state ("alarm"). tests/test_p1t9b_hero_alarm.py has that state's own checks.
    ok(g("urgent", "toast") is True and g("urgent", "face") == "alarm" and g("urgent", "heard") == "" and g("urgent", "cards") == 1
       and g("urgent", "crit") == 1 and g("urgent", "hero") == 0,
       "an urgent notification (Sys says so in the same breath) is a CRITICAL card, never an everyday line on the bar; the bar holds it as its critical state (%s)" % on.get("urgent"))
    ok(g("staged", "face") == "alarm" and g("staged", "cards") == 1 and g("staged", "heard") == "note" and g("late-urgent", "face") == "alarm"
       and str(g("late-urgent", "words")).startswith("DISKS: Disk almost full")
       and g("late-urgent", "heard") == "gone" and g("late-urgent", "cards") == 2 and g("late-urgent", "crit") == 2,
       "one sent to the bar that is called urgent later is taken back off it and becomes a card (%s)" % on.get("late-urgent"))
    ok(g("answered", "face") == "home" and g("answered", "cards") == 0,
       "when the urgent cards are closed the slot is home again (%s)" % on.get("answered"))
    ok(g("bar-unseen", "live") is False, "with no bar in view (what fullscreen reports) the stage is not live")
    ok(g("unseen:bright+note", "card") is True and g("unseen:bright+note", "toast") is True
       and g("unseen:bright+note", "face") == "home" and g("unseen:bright+note", "heard") == "",
       "then a reading is the floating card and a notification is a toast card, and nothing is sent to the bar")

off, err = res["off"]
if off is None:
    ok(False, "the switch-off run could not start: %s" % err)
else:
    def h(step, key): return (off.get(step) or {}).get(key)
    ok(h("start", "seen") is False and h("start", "live") is False, "switch OFF: the bar does not report itself, so the stage is not live")
    ok(h("bright", "card") is True and h("bright", "face") == "home" and h("bright", "heard") == "",
       "switch OFF: brightness is the floating card, as before")
    ok(h("note", "toast") is True and h("note", "face") == "home", "switch OFF: a notification is a toast card, as before")

# ---------------------------------------------------------------- 5. real notifications on a private bus
busr, err = res["bus"]
if busr is None:
    ok(False, "the real-notification run could not start: %s" % err)
else:
    def b(step, key): return (busr.get(step) or {}).get(key)
    ok(err == "" and len(busr) == 7, "real notifications: the run loads clean and all 7 readings came back (%d) %s" % (len(busr), err))
    ok(b("start", "live") is True and b("plain", "extra") == "N",
       "the fact itself: INSIDE Sys.notified the server object is not findable (lookup there: %r, N = null)" % b("plain", "extra"))
    ok(b("plain", "face") == "note" and b("plain", "words") == "BACKUPS: Backup finished  \u2014  All 1,204 files are safe"
       and b("plain", "cards") == 0 and b("plain", "heard") == "note",
       "a REAL plain notification: on the bar, no card (%s)" % busr.get("plain"))
    ok(b("default-only", "words") == "MAIL: New mail  \u2014  From Sam" and b("default-only", "cards") == 0 and b("default-only", "heard") == "note",
       "a REAL one whose only action is its click: on the bar, no card (%s)" % b("default-only", "words"))
    ok(b("buttons", "cards") == 1 and b("buttons", "hero") == 1 and b("buttons", "heard") == "" and "buttons=2" in str(b("buttons", "extra"))
       and "Files crashed" not in str(b("buttons", "words")),
       "a REAL one with View report / Dismiss: a CARD with both buttons, and nothing on the bar (%s)" % busr.get("buttons"))
    ok(b("reply", "cards") == 2 and b("reply", "hero") == 2 and b("reply", "heard") == "" and "reply=true" in str(b("reply", "extra")),
       "a REAL one with an inline reply: a CARD you can reply in, and nothing on the bar (%s)" % busr.get("reply"))
    ok(b("own-notice", "heard") == "note" and str(b("own-notice", "words")).startswith("SCREENSHOTS: Screenshot saved") and b("own-notice", "cards") == 2,
       "the shell's own notice (Sys.announce, no server object) with real ones around it: on the bar (%s)" % b("own-notice", "words"))
    ok(b("critical", "cards") == 3 and b("critical", "hero") == 2 and b("critical", "heard") == "" and b("critical", "crit") == 1 and b("reply", "crit") == 0
       and b("critical", "face") == "alarm",
       "a REAL urgent one: a CRITICAL card (the only critical one of the three), never an everyday line on the bar (%s)" % busr.get("critical"))
busoff, err = res["bus-off"]
if busoff is None:
    ok(False, "the real-notification run with the switch off could not start: %s" % err)
else:
    def bo(step, key): return (busoff.get(step) or {}).get(key)
    ok(bo("plain", "cards") == 1 and bo("default-only", "cards") == 2 and bo("buttons", "cards") == 3
       and all(bo(k, "heard") == "" and bo(k, "face") == "home" for k in ("plain", "default-only", "buttons", "reply", "critical", "own-notice")),
       "switch OFF, real notifications: every one is a card and nothing reaches the bar (cards after each: %s)"
       % [bo(k, "cards") for k in ("plain", "default-only", "buttons", "reply", "critical", "own-notice")])

print("\ntest_p1t8_bar_live_stage: %s" % ("PASS" if bad == 0 else "FAIL (%d)" % bad))
sys.exit(1 if bad else 0)
