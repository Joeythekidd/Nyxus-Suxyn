#!/usr/bin/env python3
"""T-0218: the small screens wear the Board's wine line, and do what they did before.

  PowerMenu    every tile is the layered glass with the wine line round it, no plate of its own; the asked action has the
               failing tone; actions, their order and their keys are pinned as they were
  TaskView     a desktop is a framed card that tells how many windows it holds; an empty one shows the kit's picture
  Screenshot   the four captures and the last captures are framed cards; no light is laid over the glass; the countdown
               has the line round it
  Welcome      each step stands in one framed card with its name in the line

Run: PYTHONDONTWRITEBYTECODE=1 python3 tests/test_t0218_match_small.py     (exit 0 = PASS)
"""
import pathlib, re, sys

qs = pathlib.Path(__file__).resolve().parent.parent / "quickshell"
bad = 0
def ok(cond, msg):
    global bad
    print(("PASS " if cond else "FAIL ") + msg)
    if not cond: bad += 1
def code(p): return re.sub(r"(?<!:)//[^\n]*", "", (qs / p).read_text(encoding="utf-8"))

# ---------------------------------------------------------------- PowerMenu
p = code("PowerMenu.qml")
ok("BoardFrame { z: 5; anchors.fill: parent; radius: Theme.r2;" in p and "level: act.armed ? 2 : 0" in p, "power: the wine line round a tile, in the failing tone when asked")
ok("MbPool" not in p and "rich: Theme.glassRich" in p, "power: no plate on the tile, only the layered glass")
ok(re.search(r"SeptMirrorEdge \{\s*visible: !Theme\.mxBleed", p) and "visible: Theme.rose && !Theme.mxBleed; z: 6" in p, "power: the line is the tile's one outline")
ok(re.findall(r'\{ id: "(\w+)",', p) == ["lock", "sleep", "hibernate", "logout", "restart", "shutdown", "updrestart", "updshutdown", "firmware"],
   "power: the actions as they were")
ok(all(k in p for k in ("Keys.onEscapePressed: root.escapeStep()", "Keys.onLeftPressed: root.kbStep(-1)", "Keys.onRightPressed: root.kbStep(1)",
   "Keys.onTabPressed: root.kbStep(1)", "Keys.onBacktabPressed: root.kbStep(-1)", "Keys.onSpacePressed: function (event) { root.keyRun(event); }")), "power: the keys as they were")

# ---------------------------------------------------------------- TaskView
t, f = code("TaskView.qml"), code("TaskFace.qml")
ok("id: deskFrame" in t and 'qsTr("Desktop %1").arg(colItem.modelData.name)' in t, "task view: a desktop is a card with its name in the line")
ok("drop.containsDrag || desk.hovered || colItem.modelData.id === root.activeId" in t, "task view: the line is lit where you are, under the pointer and under a dragged window")
ok("figure: String(colItem.modelData.count)" in t and "font.pixelSize: Theme.tDisplay" in f, "task view: how many windows, large")
ok('EmptyArt { name: "t-taskview"' in t and "colItem.modelData.windows.length === 0" in t, "task view: an empty desktop has its picture")
ok("MbPool" not in f and "ringed: colItem.kbHere && root.kbRow < 0" in t and t.count("FocusRing {") == 1, "task view: no plate in the card; the keyboard's place has the one ring")
ok('Accessible.name' in f and "face.reading, face.caption" in f, "task view: a screen reader hears what it heard")

# ---------------------------------------------------------------- Screenshot
s, h = code("Screenshot.qml"), code("ShotHub.qml")
ok("component DeckFrame: BoardFrame" in s and s.count("inLine: cards.inLine;") == 4 and "every(function (c) { return c.nameW <= c.width; })" in s,
   "screenshot: four framed captures, all named in the line or none")
ok(re.search(r'id: trayFrame\s*anchors\.fill: parent\s*title: tray\.slim \? "" : qsTr\("Recents"\)', s), "screenshot: the last captures stand in one card")
ok("dsOwn.known && !Theme.mxBleed" in s and "cellOwn.known && !Theme.mxBleed" in h and re.search(r"AppStage\.Plate \{\s*visible: !Theme\.mxBleed", s), "screenshot: no light and no sheet over the glass")
ok('EmptyArt { name: "cam"' in s, "screenshot: nothing taken yet has its picture")
ok("AppCap { label: grp.modelData.label; width: parent.width; ruled: true }" in h, "screenshot: a day's captures are told by the rule")
ok("BoardFrame {" in code("ShotEditor.qml") and "AskFrame {" in code("ShotCountdownCard.qml") and "BoardFrame {" in code("ShotScroll.qml"), "screenshot: the editor, the countdown and the scroll bar carry the line")

ok("component TallyCard: BoardFrame" in s and "figure: String(hub.libToday)" in s and "figure: hub.human(hub.libBytes)" in s, "screenshot: today and the folder, large, from the list the hub read")
ok("known: key > last" in s and 'day.modelData.known ? "–"' in s, "screenshot: a day the list does not hold whole is a dash, never a number")

# ---------------------------------------------------------------- Welcome
w = code("Welcome.qml")
ok(re.search(r'id: stepFrame[\s\S]{0,400}title: qsTr\("%1 · STEP %2 OF %3"\)', w), "welcome: the step's name and place in the line")
ok("visible: !stepFrame.on" in w, "welcome: they are not said twice")
ok(w.count("ruled: true; label: qsTr(") == 2, "welcome: the two headings carry the rule")

for name in ("PowerMenu", "TaskView", "TaskFace", "Screenshot", "ShotHub", "ShotCountdownCard", "ShotPinCard", "ShotScroll", "Welcome"):
    ok(not re.search(r'"#[0-9a-fA-F]{6,8}"', code(name + ".qml")), name + ": every colour is the theme's")
print("%s: %d failed" % ("FAIL" if bad else "PASS", bad))
sys.exit(1 if bad else 0)
