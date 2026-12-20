#!/usr/bin/env python3
"""P1-T9b (T-0043): the media card's glass, the hero card, the bar's critical state, and one notification in one place.

Owner-approved 2026-12-18 (task T-0043). What is checked, and how:

  1. Read from the source: the media card stands on the shared slab and draws no second glass of its own; the hero
     cards have their own top-anchored window and are wider; the bar's breath is slow (2.5 s), never goes dark, ends
     by itself and is not started under Reduce motion; no colour was invented for it; the shell's own critical
     battery warning says "urgent" as well as "notified".
  2. The real thing, run: the real Bar, Osd and Toasts are loaded headless (cage) and sent REAL notifications over a
     private session bus. Four sealed runs: as shipped, Reduce motion on, the bar switch off, the buttons switch off.
  3. The shell's OWN warning, run (Stage 1, cycle 1: the task's example is "battery 5%", and that one does not come
     over the bus): a fifth sealed run calls the real BatteryWatch._announce exactly as its _evaluate() does, for
     the 20% warning and for the critical one, then again under Do Not Disturb.

Sealed like tests/test_p1t8_bar_live_stage.py: own HOME and runtime folder, a private bus that starts nothing, no
system bus. cage / qs / dbus-run-session / gdbus are taken by full path, stepping past the runner's stand-ins.
"""
import json, os, pathlib, re, shutil, subprocess, sys, tempfile, threading

repo = pathlib.Path(__file__).resolve().parent.parent
qs = repo / "quickshell"
bad = 0
def ok(cond, msg):
    global bad
    print(("  ok   " if cond else "FAIL ") + msg)
    if not cond: bad += 1
def read(p): return (repo / p).read_text(encoding="utf-8")
def code(text): return re.sub(r"//[^\n]*", "", text)

crest_card, bar, toasts, prefs, slab, theme, battery = (code(read("quickshell/%s.qml" % n)) for n in ("MediaCrest", "Bar", "Toasts", "Prefs", "StartSlab", "Theme", "BatteryWatch"))

# ---------------------------------------------------------------- 1. the media card's glass
m = re.search(r"StartSlab \{\s*anchors\.fill: parent\s*cornerRadius: Theme\.r3\s*level: 2\s*seam: root\.bleed\s*\}", crest_card)
ok(m is not None, "media card: it stands on the shared slab (r3, level 2), with no glass value of its own; the slab's seam under Black from the Glass")
ok(re.search(r"property real richGain: Theme\.glassCornerGain", slab) is not None and re.search(r"readonly property real\s+glassCornerGain: 1\.3\b", theme) is not None,
   "that slab's corner pools reach Theme.glassCornerGain (1.3), the same number Start and the calendar draw with")
ok(not re.search(r"(?<![\w.])(SeptPane|SeptGlassEdge|SeptMirrorEdge|GlassEdge|MirrorEdge|Pane)\s*\{", crest_card) and crest_card.count("StartSlab {") == 1,
   "it draws no second glass of its own any more (no pane, edge or mirror beside the slab): one surface")
ok(crest_card.count("SkyBehind {") == 1 and crest_card.index("SkyBehind {") < crest_card.index("StartSlab {"),
   "the sky is still under the glass (one SkyBehind, before the slab)")
ok(re.search(r"Rectangle \{\s*visible: !root\.bleed\s*anchors\.fill: parent\s*radius: Theme\.r3\s*color: \"transparent\"\s*antialiasing: true\s*border\.width: Theme\.lookOutlineW", crest_card) is not None,
   "the other looks keep the seam they had")

# ---------------------------------------------------------------- 2. the hero cards' window
hw = re.search(r"\n    PanelWindow \{\s*id: hero\b(.*)", toasts, re.S)
ok(hw is not None and re.search(r"anchors \{ top: true \}", hw.group(1)) is not None and "left:" not in hw.group(1).split("ToastStack {")[0]
   and "right:" not in hw.group(1).split("ToastStack {")[0],
   "hero cards: their own layer surface, anchored to the top edge ALONE (so the compositor centres it)")
ok(hw is not None and re.search(r"ToastStack \{\s*id: heroStack.*?anchors\.horizontalCenter: parent\.horizontalCenter.*?atTop: true\s*cardW: root\.heroW", hw.group(1), re.S) is not None
   and re.search(r"readonly property int heroW: 460", toasts) is not None and re.search(r"readonly property int cardW: 380", toasts) is not None,
   "the hero pile is centred, top-down, and its cards are 460 wide (the corner card stays 380)")
ok(re.search(r"function answerable\(c\) \{\s*if \(String\(c\.remId \|\| \"\"\) !== \"\"\)\s*return true;\s*var n = root\._lookup\(c\.summary, c\.appName\);\s*return root\.actionsFor\(n\)\.length > 0 \|\| root\.canReply\(n\);", toasts) is not None
   and re.search(r"function place\(c\) \{\s*var st = root\.answerable\(c\) \? heroStack : stack;", toasts) is not None,
   "a card is a hero card when it asks for an answer: a reminder / the shell's own buttons, buttons it will really draw, or a typed reply")
ok(not re.search(r"\.(dismiss|expire)\(\)", toasts), "the record contract holds: Toasts still never dismisses or expires a server notification")

# ---------------------------------------------------------------- 3. the bar's critical state, read
br = re.search(r"SequentialAnimation \{\s*id: breathe\s*loops: midClock\.alarmBreaths\s*NumberAnimation \{ target: midClock; property: \"ember\"; to: ([\d.]+); duration: (\d+); easing\.type: Easing\.InOutSine \}\s*"
               r"NumberAnimation \{ target: midClock; property: \"ember\"; to: 1; duration: (\d+); easing\.type: Easing\.InOutSine \}", bar)
ok(br is not None and int(br.group(2)) + int(br.group(3)) == 2500 and 0.3 <= float(br.group(1)) < 1,
   "the breath: down and back on a sine, 2.5 s in all, and its low point is %s (never dark, never a blink)" % (br.group(1) if br else "?"))
n = re.search(r"readonly property int alarmBreaths: (\d+)", bar)
ok(n is not None and 1 <= int(n.group(1)) <= 24, "it ends by itself: %s breaths, then the ember rests lit (nothing on the bar animates for ever)" % (n.group(1) if n else "?"))
ok(len(re.findall(r"breathe\.restart\(\)", bar)) == 2 and len(re.findall(r"!Prefs\.reducedMotion\)\s*\{?\s*breathe\.restart\(\)", bar)) == 2
   and re.search(r"function onReducedMotionChanged\(\) \{ if \(Prefs\.reducedMotion\) \{ breathe\.stop\(\); midClock\.ember = 1; \} \}", bar) is not None,
   "Reduce motion: the breath is never started (both starts ask first), and switching it on mid-breath stops it at rest")
i = bar.index("property bool alarmUp: false"); j = bar.index("readonly property bool stageUp:")
k = bar.index("id: midEmber"); l = bar.index("id: midStage\n")
ok(not re.search(r"\"#[0-9A-Fa-f]{3,8}\"", bar[i:j] + bar[k:l]) and "Theme.swKeepDanger" in bar[k:l]
   and re.search(r"color: midClock\.stageIsAlarm \? Theme\.swKeepDanger : midNoticeLabel\.color", bar) is not None,
   "no colour was invented: the ember and the label wear Theme.swKeepDanger, the bar's own danger token (what BATTERY LOW wears)")
ok(re.search(r"Item \{\s*id: midEmber", bar) is not None and re.search(r"opacity: midClock\.alarmDrawn \? 1 : 0\s*visible: opacity > 0\.01", bar[k:l]) is not None
   and re.search(r"opacity: midClock\.ember\b", bar[k:l]) is not None and "RectangularShadow" not in bar[k:l] and "layer.enabled" not in bar[k:l],
   "the ember is one soft light inside the middle slot (no shadow, no layer), in the scene only while the urgent face is drawn; the breath moves its opacity only")
ok(re.search(r"readonly property bool stageUp: bar\.liveStageOn && \(osdUp \|\| noteUp \|\| alarmUp\)", bar) is not None
   and re.search(r"var a = bar\.stageSeen \? Prefs\.stageAlarm : null;", bar) is not None,
   "it is the live stage's: with the switch off, or no bar in view, nothing of it is drawn")
ok(re.search(r"property var stageAlarm: null", prefs) is not None and "SettingsStore" not in prefs,
   "Prefs carries the waiting urgent notification as a state (and still does not name SettingsStore)")

# ---------------------------------------------------------------- 3b. the shell's own critical warning, read
ok(re.search(r"function _announce\(summary, body, critical, soundEv\) \{\s*Sys\.announce\(summary, body, \"Battery\", soundEv \|\| \"notification\", critical\);\s*"
             r"if \(critical\)\s*Sys\.urgent\(summary, body, \"Battery\"\);\s*\}", battery) is not None,
   "the battery watch: every warning goes through Sys.announce, and the CRITICAL one then says Sys.urgent too (same words, same app name)")
ok(re.search(r"watch\._announce\(watch\.criticalTitle,[^;]*?true, \"battery-critical\"\);", battery, re.S) is not None
   and 'criticalTitle: qsTr("Battery critically low")' in battery
   and re.search(r"watch\._announce\(qsTr\(\"Battery low\"\),[^;]*?false, \"battery-low\"\);", battery, re.S) is not None
   and re.search(r"watch\._announce\(qsTr\(\"Running on battery\"\),[^;]*?false, \"unplug\"\);", battery, re.S) is not None
   and battery.count("_announce(") == 4 and battery.count("Sys.urgent(") == 1,
   "only the critical level is sent as critical: the 20% warning and the charger notice stay everyday notices")

# ---------------------------------------------------------------- 4. the real thing, run
ENTRY = r'''
import Quickshell
import Quickshell.Io
import QtQuick
ShellRoot {
    id: root
    Bar { id: bar0; screen: Quickshell.screens[0] }
    Osd { id: osd }
    Toasts { id: toasts }
    property string heard: ""
    property real lowest: 1
    Connections {
        target: Prefs
        function onStageNote(app, title, body) { root.heard += "note;"; }
    }
    Connections { target: bar0; function onStageEmberChanged() { if (bar0.stageEmber < root.lowest) root.lowest = bar0.stageEmber; } }
    function crit(st) { var n = 0; for (var i = 0; i < st.count; i++) { var c = st.cardAt(i); if (c && !st.goneAt(i) && c.urgency === "critical") n++; } return n; }
    function live(st) { var n = 0; for (var i = 0; i < st.count; i++) if (!st.goneAt(i)) n++; return n; }
    function say(step) {
        var h0 = toasts.heroPile.cardAt(0), c0 = toasts.cornerPile.cardAt(0);
        console.log("P1T9B " + JSON.stringify({ step: step, face: bar0.stageFace, words: bar0.stageWords, crest: bar0.crestNotice,
            ember: Math.round(bar0.stageEmber * 1000) / 1000, lowest: Math.round(root.lowest * 1000) / 1000, breathing: bar0.stageBreathing,
            hero: root.live(toasts.heroPile), corner: root.live(toasts.cornerPile), heroCrit: root.crit(toasts.heroPile), cornerCrit: root.crit(toasts.cornerPile),
            heroUp: toasts.heroWindow.visible, cornerUp: toasts.visible, heroW: h0 ? Math.round(h0.width) : 0, cornerW: c0 ? Math.round(c0.width) : 0,
            alarm: Prefs.stageAlarm ? Prefs.stageAlarm.title : "", heard: root.heard, live: Prefs.stageLive }));
        root.heard = "";
    }
    function notify(app, summary, body, actions, hints) {
        return ["@GDBUS@", "call", "--session", "--dest", "org.freedesktop.Notifications", "--object-path", "/org/freedesktop/Notifications",
                "--method", "org.freedesktop.Notifications.Notify", app, "0", "", summary, body, actions, hints, "60000"];
    }
    Process { id: nButtons; command: root.notify("Crash helper", "Files crashed", "A report is ready", "['report', 'View report', 'dismiss', 'Dismiss']", "{}") }
    Process { id: nPlain;   command: root.notify("Backups", "Backup finished", "All 1,204 files are safe", "[]", "{}") }
    Process { id: nReply;   command: root.notify("Chat", "Sam", "Lunch?", "['inline-reply', 'Reply']", "{}") }
    Process { id: nCrit;    command: root.notify("Power", "Battery critically low", "5% left", "[]", "{'urgency': <byte 2>}") }
    Process { id: nCritB;   command: root.notify("Disks", "Disk is failing", "Back up now", "['open', 'Open Disks']", "{'urgency': <byte 2>}") }
    // [wait before it in ms, what to do]
    property var plan: [
        [2500, function () { root.say("start"); nButtons.running = true; }],
        [900,  function () { root.say("buttons"); nPlain.running = true; }],
        [900,  function () { root.say("plain"); nReply.running = true; }],
        [900,  function () { root.say("reply"); nCrit.running = true; }],
        [900,  function () { root.say("critical"); }],
        [900,  function () { root.say("critical+0.9s"); osd.bright = 0.62; osd.brightKnown = true; osd.flash("brightness"); }],
        [400,  function () { root.say("reading"); }],
        [2300, function () { root.say("reading-over"); nPlain.running = true; }],
        [900,  function () { root.say("plain-while-urgent"); toasts.cornerPile.closeAllCards(); }],
        [900,  function () { root.say("answered"); nCritB.running = true; }],
        [900,  function () { root.say("urgent-with-button"); }],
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
# The shell's own warning: the real BatteryWatch, called as its _evaluate() calls it. Nothing comes over the bus.
PLAN_BATTERY = r'''    property var plan: [
        [2500, function () { root.say("start"); BatteryWatch._announce("Battery low", "18% left. A good moment to find the charger.", false, "battery-low"); }],
        [900,  function () { root.say("low"); }],
        [4600, function () { root.say("low-over"); BatteryWatch._announce("Battery critically low", "5% left. Plug in now.", true, "battery-critical"); }],
        [900,  function () { root.say("critical"); }],
        [5500, function () { root.say("critical+6.4s"); toasts.cornerPile.closeAllCards(); toasts.heroPile.closeAllCards(); }],
        [900,  function () { root.say("answered"); Sys.dnd = true;
                             BatteryWatch._announce("Battery low", "18% left. A good moment to find the charger.", false, "battery-low"); }],
        [900,  function () { root.say("quiet-low"); BatteryWatch._announce("Battery critically low", "4% left. Plug in now.", true, "battery-critical"); }],
        [900,  function () { root.say("quiet-critical"); }],
        [200,  function () { Qt.quit(); }]
    ]
'''
# PRP-0069 / PRP-0070 (T-0044): the real _evaluate(), driven. In this run's COPY of Sys.qml the three battery readings
# are plain properties the plan can set (on a real machine UPower sets them); BatteryWatch, Bar and Toasts are as shipped.
PLAN_CHARGER = r'''    function cut(it, s) {      // is the line with `s` in it cut short on the bar? "" = not found
        if (!it) return "";
        if (it.visible && it.truncated !== undefined && String(it.text || "").indexOf(s) >= 0) return it.truncated ? "cut" : "whole";
        for (var i = 0; i < (it.children || []).length; i++) { var r = root.cut(it.children[i], s); if (r) return r; }
        return "";
    }
    property var plan: [
        [2500, function () { root.say("start"); BatteryWatch.start(); Sys.batteryCharging = false; Sys.batteryPercent = 50; Sys.hasBattery = true; }],
        [300,  function () { Sys.batteryPercent = 18; }],
        [900,  function () { root.say("low"); }],
        [4600, function () { root.say("low-over"); Sys.batteryPercent = 5; }],
        [900,  function () { root.say("critical"); console.log("P1T9B " + JSON.stringify({ step: "fits", is: root.cut(bar0.contentItem, "Plug in now") })); Sys.batteryCharging = true; }],
        [900,  function () { root.say("plugged-in"); Sys.batteryCharging = false; }],
        [900,  function () { root.say("pulled-again"); SettingsStore.setValue("notify_battery", false); Sys.batteryCharging = true; }],
        [900,  function () { root.say("plugged-in-muted"); SettingsStore.setValue("notify_battery", true); Sys.batteryPercent = 50; Sys.batteryCharging = false; }],
        [900,  function () { root.say("unplugged-at-50"); }],
        [200,  function () { Qt.quit(); }]
    ]
'''
def settable_battery(tree):
    p = tree / "Sys.qml"; s = p.read_text(encoding="utf-8")
    for pat, new in ((r"readonly property bool hasBattery: [^\n]*\n", "property bool hasBattery: false\n"),
                     (r"readonly property int batteryPercent: \{.*?\n    \}\n", "property int batteryPercent: 0\n"),
                     (r"readonly property bool batteryCharging: battery !== null.*?PendingCharge\)\n", "property bool batteryCharging: false\n")):
        s, n = re.subn(pat, lambda _m: new, s, count=1, flags=re.S)
        assert n == 1, pat
    p.write_text(s, encoding="utf-8")

def with_plan(plan):
    a = ENTRY.index("    property var plan: ["); b = ENTRY.index("    property int at: 0")
    return ENTRY[:a] + plan + ENTRY[b:]

BUS_CONF = """<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN" "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
<busconfig><type>session</type><listen>unix:dir=%s</listen><auth>EXTERNAL</auth>
<policy context="default"><allow send_destination="*" eavesdrop="true"/><allow eavesdrop="true"/><allow own="*"/></policy></busconfig>
"""
def real(tool):
    for d in os.environ.get("PATH", "/usr/bin").split(os.pathsep):
        p = os.path.join(d or ".", tool)
        try:
            if os.path.isfile(p) and os.access(p, os.X_OK) and b"TRIPWIRE" not in open(p, "rb").read(256): return p
        except OSError: pass
    return None

def run(settings, entry=None, patch=None):
    at = {tool: real(tool) for tool in ("cage", "qs", "dbus-run-session", "gdbus")}
    for tool in at:
        if not at[tool]: return None, "%s is not installed" % tool
    work = pathlib.Path(tempfile.mkdtemp(prefix="p1t9b-"))
    try:
        tree = work / "tree"
        shutil.copytree(qs, tree, ignore=shutil.ignore_patterns("__pycache__", "*.bak*", ".git"))
        (tree / "zz_p1t9b.qml").write_text((entry or ENTRY).replace('"@GDBUS@"', json.dumps(at["gdbus"])), encoding="utf-8")
        if patch: patch(tree)
        home, rt = work / "h", work / "r"
        (home / ".config/nyxus").mkdir(parents=True); rt.mkdir(mode=0o700)
        # toast_seconds 30: no card leaves by itself during the run, so the piles can be counted
        (home / ".config/nyxus/settings.json").write_text(json.dumps(dict({"schema_version": 5, "toast_seconds": 30}, **settings)))
        (work / "bin").mkdir()
        for tool in ("nyxus-brightness", "udevadm"):      # the run must not hear this machine's backlight (see test_p1t8)
            (work / "bin" / tool).write_text("#!/bin/sh\nexit 0\n"); (work / "bin" / tool).chmod(0o755)
        env = {"LANG": "C.UTF-8", "PATH": "%s%s%s" % (work / "bin", os.pathsep, os.environ.get("PATH", "/usr/bin")), "HOME": str(home), "XDG_RUNTIME_DIR": str(rt),
               "PYTHONDONTWRITEBYTECODE": "1", "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/p1t9b-system-bus", "WLR_BACKENDS": "headless",
               "WLR_LIBINPUT_NO_DEVICES": "1", "WLR_RENDERER": "pixman", "QT_QPA_PLATFORM": "wayland"}
        (work / "bus").mkdir(mode=0o700); (work / "bus.conf").write_text(BUS_CONF % (work / "bus"))
        cmd = [at["dbus-run-session"], "--config-file", str(work / "bus.conf"), "--", "timeout", "-k", "5", "60", at["cage"], "--", at["qs"], "-p", str(tree / "zz_p1t9b.qml")]
        r = subprocess.run(cmd, env=env, capture_output=True, text=True)
        log = re.sub(r"\x1b\[[0-9;]*m", "", r.stdout + r.stderr)
        if os.environ.get("P1T9B_LOG"):          # keep the run's full log for a reader: P1T9B_LOG=/some/prefix
            open("%s-%s.log" % (os.environ["P1T9B_LOG"], "-".join(sorted(settings)) or "shipped"), "w").write(log)
        out = {}
        for mm in re.finditer(r"P1T9B (\{.*\})", log):
            d = json.loads(mm.group(1)); out[d["step"]] = d
        errs = [ln for ln in log.split("\n") if re.search(r"(ReferenceError|TypeError|is not a type|is not defined|Cannot assign|Failed to load configuration)", ln)
                and re.search(r"(Bar|Osd|Toasts|Prefs|MediaCrest|BatteryWatch|zz_p1t9b)\.qml", ln)]
        return out, "\n".join(errs[:5])
    finally:
        shutil.rmtree(work, ignore_errors=True)

res = {}
def go(name, settings, entry=None, patch=None): res[name] = run(settings, entry, patch)
th = [threading.Thread(target=go, args=("shipped", {})), threading.Thread(target=go, args=("still", {"reduced_motion": True})),
      threading.Thread(target=go, args=("bar-off", {"bar_live_stage": False})), threading.Thread(target=go, args=("no-buttons", {"toast_actions": False})),
      threading.Thread(target=go, args=("battery", {}, with_plan(PLAN_BATTERY))),
      threading.Thread(target=go, args=("charger", {}, with_plan(PLAN_CHARGER), settable_battery))]
for t in th: t.start()
for t in th: t.join()

on, err = res["shipped"]
if on is None:
    ok(False, "the real run could not start: %s" % err)
else:
    def g(step, key): return (on.get(step) or {}).get(key)
    ok(err == "" and len(on) == 11, "as shipped: the real Bar, Osd and Toasts load clean and all 11 readings came back (%d) %s" % (len(on), err))
    ok(g("start", "live") is True and g("start", "face") == "home" and g("start", "alarm") == "" and g("start", "hero") == 0 and g("start", "heroUp") is False,
       "at rest: the slot is home, nothing is urgent, the hero window is not up")
    ok(g("buttons", "hero") == 1 and g("buttons", "corner") == 0 and g("buttons", "heroUp") is True and g("buttons", "cornerUp") is False
       and g("buttons", "heroW") == 460 and g("buttons", "face") == "home" and g("buttons", "heard") == "",
       "a REAL notification with buttons: a HERO card (460 wide, in the hero window), nothing in the corner, nothing on the bar's slot (%s)" % on.get("buttons"))
    ok(g("buttons", "crest") == "Files crashed", "it became a card, so the crest at the right end still writes it, as before (%r)" % g("buttons", "crest"))
    ok(g("plain", "face") == "note" and g("plain", "heard") == "note;" and g("plain", "hero") == 1 and g("plain", "corner") == 0
       and g("plain", "crest") != "Backup finished",
       "PRP-0043: an everyday one goes to the middle slot and the crest does NOT write it a second time (crest holds %r)" % g("plain", "crest"))
    ok(g("reply", "hero") == 2 and g("reply", "corner") == 0, "a REAL one that takes a typed reply: a hero card too (%s hero, %s corner)" % (g("reply", "hero"), g("reply", "corner")))
    ok(g("critical", "corner") == 1 and g("critical", "cornerCrit") == 1 and g("critical", "hero") == 2 and g("critical", "cornerW") == 380
       and g("critical", "alarm") == "Battery critically low",
       "a REAL urgent one with nothing to press: a critical card in the corner (380 wide), and it is named as the one that is waiting (%s)" % on.get("critical"))
    ok(g("critical", "face") == "alarm" and g("critical", "words") == "POWER: Battery critically low  \u2014  5% left" and g("critical", "heard") == ""
       and g("critical", "crest") != "Battery critically low",
       "the bar's slot holds it as the critical state (never sent as an everyday line), and the crest does not write it a second time (%r / crest %r)"
       % (g("critical", "words"), g("critical", "crest")))
    ok(g("critical", "breathing") is True and g("critical+0.9s", "breathing") is True
       and 0.42 - 0.005 <= (g("critical+0.9s", "lowest") or 0) < 0.9 and (g("critical+0.9s", "ember") or 0) >= 0.42 - 0.005,
       "it breathes: the ember moves and never goes below its low point 0.42 (lowest seen %s)" % g("critical+0.9s", "lowest"))
    ok(g("reading", "face") == "osd" and g("reading", "breathing") is False and g("reading", "ember") == 1,
       "a hardware reading still takes the slot; while the urgent face is not the one drawn, nothing breathes and the ember is at rest")
    ok(g("reading-over", "face") == "alarm" and g("reading-over", "breathing") is True and g("reading-over", "alarm") == "Battery critically low",
       "the reading over, the urgent one has the slot back (it lasts as long as its card, not a few seconds)")
    ok(g("plain-while-urgent", "face") == "alarm" and g("plain-while-urgent", "crest") == "Backup finished",
       "an everyday one that arrives while the slot is held is written on the crest (it is not lost from the bar) (%r)" % g("plain-while-urgent", "crest"))
    ok(g("answered", "alarm") == "" and g("answered", "face") == "home" and g("answered", "breathing") is False and g("answered", "ember") == 1
       and g("answered", "corner") == 0 and g("answered", "hero") == 2,
       "its card closed: nothing is urgent any more, the slot is home (the note the crest wrote is not written again), the breath has stopped; the hero cards are untouched (%s)" % on.get("answered"))
    ok(g("urgent-with-button", "hero") == 3 and g("urgent-with-button", "heroCrit") == 1 and g("urgent-with-button", "corner") == 0
       and g("urgent-with-button", "alarm") == "Disk is failing" and g("urgent-with-button", "face") == "alarm",
       "an urgent one WITH a button: a critical HERO card, and the bar's critical state for it (%s)" % on.get("urgent-with-button"))

st, err = res["still"]
if st is None:
    ok(False, "the Reduce motion run could not start: %s" % err)
else:
    def s(step, key): return (st.get(step) or {}).get(key)
    ok(err == "" and s("critical", "face") == "alarm" and s("critical", "breathing") is False and s("critical", "ember") == 1
       and s("critical+0.9s", "breathing") is False and s("critical+0.9s", "lowest") == 1 and s("reading-over", "breathing") is False
       and s("urgent-with-button", "lowest") == 1,
       "Reduce motion: the critical state is shown and NEVER moves (ember at rest in every reading, lowest seen %s) %s" % (s("urgent-with-button", "lowest"), err))

off, err = res["bar-off"]
if off is None:
    ok(False, "the switch-off run could not start: %s" % err)
else:
    def o(step, key): return (off.get(step) or {}).get(key)
    ok(err == "" and o("buttons", "hero") == 1 and o("reply", "hero") == 2 and o("plain", "corner") == 1,
       "bar switch OFF: a card that asks for an answer is still a hero card; an everyday one is a corner card, as before %s" % err)
    ok(o("critical", "cornerCrit") == 1 and o("critical", "face") == "home" and o("critical", "breathing") is False
       and all(o(k, "face") == "home" and o(k, "lowest") == 1 for k in off)
       and o("critical", "crest") == "Battery critically low" and o("plain", "crest") == "Backup finished",
       "bar switch OFF: the slot never leaves home and nothing breathes; the crest writes each notification, as before (%r, %r)"
       % (o("plain", "crest"), o("critical", "crest")))

nb, err = res["no-buttons"]
if nb is None:
    ok(False, "the buttons-off run could not start: %s" % err)
else:
    def q(step, key): return (nb.get(step) or {}).get(key)
    ok(err == "" and q("buttons", "hero") == 0 and q("buttons", "corner") == 1 and q("reply", "hero") == 1,
       "buttons switched off in Settings: that card draws no button, so it is a corner card; one that takes a reply is still a hero card (%s) %s"
       % (nb.get("reply"), err))

bt, err = res["battery"]
if bt is None:
    ok(False, "the battery run could not start: %s" % err)
else:
    def b(step, key): return (bt.get(step) or {}).get(key)
    ok(err == "" and len(bt) == 8, "the shell's own warning: the real BatteryWatch, Bar and Toasts load clean and all 8 readings came back (%d) %s" % (len(bt), err))
    ok(b("low", "face") == "note" and b("low", "heard") == "note;" and b("low", "alarm") == "" and b("low", "corner") == 0 and b("low", "hero") == 0
       and b("low", "breathing") is False and b("low-over", "face") == "home",
       "the 20%% warning is an everyday line, as before: on the middle slot, no card, nothing urgent, gone by itself (%s)" % bt.get("low"))
    ok(b("critical", "face") == "alarm" and b("critical", "alarm") == "Battery critically low" and b("critical", "heard") == ""
       and b("critical", "words") == "BATTERY: Battery critically low  \u2014  5% left. Plug in now.",
       "the CRITICAL battery warning, through BatteryWatch._announce: the bar's critical state, never an everyday line (%r)" % b("critical", "words"))
    ok(b("critical", "corner") == 1 and b("critical", "cornerCrit") == 1 and b("critical", "hero") == 0 and b("critical", "breathing") is True
       and b("critical", "crest") != "Battery critically low",
       "it is a critical card (nothing to press, so in the corner), the ember breathes, and the crest does not write it a second time (%s)" % bt.get("critical"))
    ok(b("critical+6.4s", "face") == "alarm" and b("critical+6.4s", "alarm") == "Battery critically low" and b("critical+6.4s", "corner") == 1
       and b("critical+6.4s", "cornerCrit") == 1,
       "6.4 s later it is all still there: the last warning before the machine stops waits for its answer (%s)" % bt.get("critical+6.4s"))
    ok(b("answered", "face") == "home" and b("answered", "alarm") == "" and b("answered", "corner") == 0 and b("answered", "breathing") is False,
       "its card closed: the slot is home and nothing is urgent")
    ok(b("quiet-low", "face") == "home" and b("quiet-low", "corner") == 0 and b("quiet-low", "hero") == 0 and b("quiet-low", "heard") == "" and b("quiet-low", "alarm") == "",
       "under Do Not Disturb the 20%% warning is held back, as before (%s)" % bt.get("quiet-low"))
    ok(b("quiet-critical", "face") == "alarm" and b("quiet-critical", "alarm") == "Battery critically low" and b("quiet-critical", "cornerCrit") == 1
       and b("quiet-critical", "corner") == 1,
       "under Do Not Disturb the CRITICAL one still comes, as a critical card with the bar's critical state (GAP-933) (%s)" % bt.get("quiet-critical"))

ch, err = res["charger"]
if ch is None:
    ok(False, "the charger run could not start: %s" % err)
else:
    def c(step, key): return (ch.get(step) or {}).get(key)
    ok(err == "" and len(ch) == 9, "the charger: the real BatteryWatch._evaluate() ran and all 9 readings came back (%d) %s" % (len(ch), err))
    ok(c("low", "face") == "note" and c("low", "words").endswith("18% left. A good moment to find the charger.") and c("low", "alarm") == "",
       "crossing 20%%: one everyday line (%r)" % c("low", "words"))
    ok(c("critical", "face") == "alarm" and c("critical", "words") == "BATTERY: Battery critically low  \u2014  5% left. Plug in now." and c("critical", "cornerCrit") == 1,
       "crossing 10%%: the critical card and the bar's critical state (%r)" % c("critical", "words"))
    ok(c("fits", "is") == "whole", "and the bar shows that line whole, not cut off before what to do (%r)" % c("fits", "is"))
    ok(c("plugged-in", "face") == "home" and c("plugged-in", "alarm") == "" and c("plugged-in", "corner") == 0 and c("plugged-in", "breathing") is False,
       "the charger goes in: the card and the critical state go at once (%s)" % ch.get("plugged-in"))
    ok(c("pulled-again", "face") == "alarm" and c("pulled-again", "cornerCrit") == 1 and c("pulled-again", "corner") == 1 and c("pulled-again", "heard") == "",
       "pulled out again at 5%%: the critical warning is back, and it is the only notice (%s)" % ch.get("pulled-again"))
    ok(c("plugged-in-muted", "alarm") == "" and c("plugged-in-muted", "corner") == 0, "with the warnings switched off meanwhile, charging still takes the card down")
    ok(c("unplugged-at-50", "face") == "note" and c("unplugged-at-50", "words").endswith("The charger was unplugged \u00b7 50% left") and c("unplugged-at-50", "corner") == 0,
       "unplugged at 50%%: an everyday line, as before (%r)" % c("unplugged-at-50", "words"))

print("\ntest_p1t9b_hero_alarm: %s" % ("PASS" if bad == 0 else "FAIL (%d)" % bad))
sys.exit(1 if bad else 0)
