#!/usr/bin/env python3
"""P0-LoginB: the login picture over the desktop (LoginCurtain.qml) and the sky's own "I am painted" report (Headliner.qml).

Two defects, held shut here by reading the two files:
  1. LoginCurtain was up from its first instant and read the setting afterwards, through two files that load on their
     own time: with `login_curtain` false the picture was mapped over the visible desktop and taken away a second later.
     It must be DOWN until the setting has been read, read it once from one place, and never be raised again.
  2. Headliner told Bus.skyPainted only after two more frames, and a still sky (battery, Reduce motion) draws none by
     itself: the report came 12 to 18 s late. It must ask for those frames and report within a short bound regardless.
Reads repo files only."""
import pathlib, re, sys

repo = pathlib.Path(__file__).resolve().parent.parent
bad = 0
def ok(c, m):
    global bad
    print(("PASS " if c else "FAIL ") + m); bad += 0 if c else 1
def code(s):
    return re.sub(r"//[^\n]*", "", s)

cur = code((repo / "quickshell/LoginCurtain.qml").read_text(encoding="utf-8"))
ok(re.search(r"\n    property bool up: false\n", cur) is not None, "LoginCurtain: `up` starts false (nothing is raised before the setting is known)")
ups = re.findall(r"cur\.up\s*=\s*([^;\n]+)", cur)
ok(sorted(ups) == sorted(["want && (cur.forced || fresh)", "false"]),
   "LoginCurtain: `up` is written in exactly two places: the one decision, and the drop (found: %s)" % ups)
done = cur.find("Component.onCompleted: {"); dec = cur.find("cur.up = want && (cur.forced || fresh)")
ok(0 <= done < dec and "var want = cur.wanted();" in cur[done:dec], "LoginCurtain: the decision is made as the curtain is built, from wanted()")
ok(re.search(r"FileView \{\s*id: pref\s*path: \(Quickshell\.env\(\"HOME\"\) \|\| \"\"\) \+ \"/\.config/nyxus/settings\.json\"\s*blockLoading: true", cur) is not None
   and "JSON.parse(pref.text())" in cur, "LoginCurtain: the setting is read from settings.json itself, synchronously")
ok("j.login_curtain === false" in cur and 'Quickshell.env("NYXUS_LOGIN_CURTAIN") === "0"' in cur and "if (cur.forced) return true;" in cur,
   "LoginCurtain: stored false or NYXUS_LOGIN_CURTAIN=0 = not wanted; the test bench's =1 still forces it")
ok("Prefs.loginCurtain" not in cur and "allowed" not in cur, "LoginCurtain: the two-file `allowed` race is gone (one source only)")
ok(re.search(r"function drop\(\) \{ settle\.stop\(\); iconsWait\.stop\(\); done\.stop\(\); cur\.up = false; \}", cur) is not None,
   "LoginCurtain: drop() stops its timers")
ok("model: cur.up ? Quickshell.screens : []" in cur and 'Timer { id: cap; interval: Theme.loginCurtainCapMs; running: cur.up; onTriggered: cur.lift() }' in cur,
   "LoginCurtain: the windows exist only while up, and the safety cap still lifts it")

head = code((repo / "quickshell/Headliner.qml").read_text(encoding="utf-8"))
ok(len(re.findall(r"Bus\.skyPainted \+= 1", head)) == 1 and "function _reportPainted(how) {" in head
   and re.search(r"function _reportPainted\(how\) \{\s*if \(root\._paintedDone\) return;\s*root\._paintedDone = true;\s*Bus\.skyPainted \+= 1;", head) is not None,
   "Headliner: Bus.skyPainted is raised in one place, once per window")
ok(re.search(r"if \(root\._framesSince >= 2\) root\._reportPainted\(\"frames\"\);", head) is not None, "Headliner: two frames after ready still report it")
m = re.search(r"readonly property int _paintCapMs: (\d+)", head); n = re.search(r"readonly property int _paintNudgeMs: (\d+)", head)
ok(m is not None and 0 < int(m.group(1)) <= 300 and n is not None and 0 < int(n.group(1)) <= 33, "Headliner: the bound is at most 300 ms and the frame request at most 33 ms apart")
gate = r"running: root\._paintReady && !root\._paintedDone"
ok(re.search(r"Timer \{\s*interval: root\._paintNudgeMs; repeat: true; triggeredOnStart: true\s*%s\s*onTriggered: \{ var w = skyItem\.Window\.window; if \(w\) w\.update\(\); \}" % gate, head) is not None,
   "Headliner: while ready and not yet reported, the window is asked for a frame each tick (no waiting on the twinkle)")
ok(re.search(r"Timer \{\s*interval: root\._paintCapMs\s*%s\s*onTriggered: root\._reportPainted\(\"cap\"\)" % gate, head) is not None,
   "Headliner: and it is reported at the bound regardless")
ok("_saving" not in re.search(r"function _reportPainted.*?_reportPainted\(\"cap\"\)\s*\}", head, re.S).group(0),
   "Headliner: none of this depends on battery state (the still sky is reported like the moving one)")

print("test_p0_loginb_handoff: %s" % ("PASS" if not bad else "FAIL (%d)" % bad))
sys.exit(1 if bad else 0)
