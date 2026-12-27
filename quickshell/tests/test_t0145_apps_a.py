#!/usr/bin/env python3
"""test_t0145_apps_a.py [TREE]: the centre-pieces of the Store, System Monitor, Clock and Screenshot (T-0145).

  1. the kit is one file (storekit/AppStage.qml) with the parts the four apps share, and it keeps its promises: a
     thing's colour is READ from its picture (never a table of colours), a picture is never fetched from a network,
     a picture is read once (AppStageOwn.js), no clock runs, and the kit names no colour of its own
  2. Qt's own qmllint finds no error in any file the pass touched
  3. Store: every app icon stands in its own light, the Home window's shelf of featured apps is made of buttons that
     a screen reader can name, and the banner still answers Enter, the arrows and the Menu key
  4. System Monitor: the stage lists the page's own rows (win.topRows), carries the CPU / Memory / Disk / GPU switch,
     opens a program and its menu, and the Top consumers card returns when the stage steps aside; a program's mark is
     its app's icon or none; "none" is not remembered before the list of apps has arrived (the planted fault is caught)
  5. Clock: the sky reads the cities and the moment the rows already use, takes its two colours from the look's
     tokens, and a point selects its city; the big dials ask for depth and the dial draws it once
  6. Screenshot: a capture's colour is read from the picture on show, not from the file a second time; the newest
     stands in the viewfinder; the empty table says so
  7. the one new word of the pass is in the catalogue, in Spanish and in French

Exit 0 = all pass. It reads the tree and writes nothing into it."""
import os, re, subprocess, sys

ARGS = [a for a in sys.argv[1:] if not a.startswith("--")]
ROOT = os.path.abspath(ARGS[0] if ARGS else os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
fails = 0


def ok(cond, what, extra=""):
    global fails
    if not cond:
        fails += 1
    print(("ok    " if cond else "FAIL  ") + what + ("" if cond or not extra else ": " + str(extra)[:600]))


def read(name):
    try:
        with open(os.path.join(ROOT, name), encoding="utf-8") as fh:
            return fh.read()
    except OSError:
        return ""


def code(src):
    """The source without its comments (strings stay: a qsTr is a string)."""
    return re.sub(r"(?m)(^|[^:\"'])//[^\n]*", r"\1", src)


def part(src, head):
    """The braces block that starts at the first line holding `head` ('' when it is not there)."""
    i = src.find(head)
    if i < 0:
        return ""
    j = src.find("{", i)
    depth = 0
    for k in range(j, len(src)):
        depth += {"{": 1, "}": -1}.get(src[k], 0)
        if depth == 0:
            return src[i:k + 1]
    return ""


def around(src, head):
    """The braces block that HOLDS the first line with `head` (an item, found by its id)."""
    i = src.find(head)
    if i < 0:
        return ""
    depth = 0
    for j in range(i, -1, -1):
        if src[j] == "}":
            depth += 1
        elif src[j] == "{":
            if depth == 0:
                break
            depth -= 1
    else:
        return ""
    depth = 0
    for k in range(j, len(src)):
        depth += {"{": 1, "}": -1}.get(src[k], 0)
        if depth == 0:
            return src[j:k + 1]
    return ""


TOUCHED = ["Store.qml", "storekit/AppStage.qml", "storekit/StoreIcon.qml", "storekit/StoreHome.qml",
           "Sysmon.qml", "sysmon/SmOverview.qml", "sysmon/SmProcesses.qml", "sysmon/SmStartup.qml", "sysmon/SmPanel.qml",
           "sysmon/SmStorage.qml", "sysmon/SmNetwork.qml", "sysmon/SmGpu.qml", "sysmon/SmPower.qml", "sysmon/SmCpu.qml", "sysmon/SmThermal.qml",
           "ClockApp.qml", "ClockDial.qml", "Screenshot.qml", "ShotHub.qml"]

# ══ 1. the kit ═══════════════════════════════════════════════════════════════════════════════════════════════════
kit = read("storekit/AppStage.qml")
kc = code(kit)
for name in ("Own", "Light", "Mark", "Hairline", "Plate"):
    ok(re.search(r"\bcomponent %s\s*:" % name, kc) is not None, "the kit has %s" % name)
own = part(kc, "component Own:")
ok("getImageData" in own and "drawImage" in own, "Own reads the colour from the picture's own dots")
ok(re.search(r"#[0-9A-Fa-f]{6}\b", kc) is None and "Qt.rgba(" not in kc.replace("Qt.rgba(gw", ""), "the kit names no colour of its own", re.findall(r"#[0-9A-Fa-f]{6}\b", kc)[:3])
ok("http" not in own and re.search(r'indexOf\("file:"\) === 0', own) is not None, "Own takes a file or an icon-set address only: nothing is fetched from a network")
ok("Seen.has(" in own and "Seen.put(" in own, "a picture is read once and remembered")
ok("property Image picture" in own and re.search(r"drawImage\(pic === null \? src : pic", own) is not None, "a picture already on show is read from there")
ok(re.search(r"\bTimer\b|loops:\s*Animation\.Infinite|running:\s*true", kc) is None, "nothing in the kit runs by itself")
ok("pragma ComponentBehavior: Bound" not in kit, "the kit's parts can be used from the four apps' files (not bound to this one)")
seen = read("storekit/AppStageOwn.js")
ok(seen.lstrip().startswith(".pragma library"), "the memory of read pictures is one table for the whole shell")
light = part(kc, "component Light:")
ok("Theme.mxGlowA > 0" in light, "under Reduce transparency a thing's light is not drawn")
others = [f for f in sorted(os.listdir(os.path.join(ROOT, "storekit"))) if f.startswith("AppStage")] if kit else []
ok(others == ["AppStage.qml", "AppStageOwn.js"], "the kit is one file and its memory", others)

# ══ 2. qmllint ═══════════════════════════════════════════════════════════════════════════════════════════════════
LINT = "/usr/lib/qt6/bin/qmllint"
if os.path.exists(LINT):
    for f in TOUCHED:
        if not os.path.exists(os.path.join(ROOT, f)):
            ok(False, "qmllint: %s is there" % f)
            continue
        r = subprocess.run([LINT, f], cwd=ROOT, capture_output=True, text=True)
        errs = [l for l in (r.stdout + r.stderr).splitlines() if l.startswith("Error")]
        ok(not errs, "qmllint: no error in %s" % f, errs[:2])
else:
    ok(False, "qmllint (Qt 6) is installed")

# ══ 3. Store ═════════════════════════════════════════════════════════════════════════════════════════════════════
icon = code(read("storekit/StoreIcon.qml"))
ok("AppStage.Own" in icon and "AppStage.Light" in icon, "every Store icon reads its own colour and stands in its light")
ok(re.search(r"readonly property color tint:\s*icOwn\.tint", icon) is not None, "an icon says its colour, for what belongs to the same app")
home = code(read("storekit/StoreHome.qml"))
shelf = around(home, "id: dots")
ok("home.s.featured" in shelf and "Accessible.role: Accessible.Button" in shelf and "Accessible.name" in shelf and "TapHandler" in shelf,
   "the shelf: every featured app is a named button")
ok("StoreIcon" in shelf, "the shelf shows the apps' own marks")
hero = around(home, "id: heroBox")
for need, what in (("Keys.onReturnPressed: home.s.openDetail(home.hero)", "Enter opens the featured app"),
                   ("Keys.onMenuPressed: home.s.appMenu(home.hero", "the Menu key opens its menu"),
                   ("Qt.Key_Left", "the arrows change the featured app"),
                   ("StoreAction { store: home.s; app: home.hero", "Install stays on the banner"),
                   ('qsTr("Details")', "Details stays on the banner")):
    ok(need in hero, "the banner: " + what)
ok("MultiEffect" not in home, "the window's light is the app's own colour, not a blurred copy of its icon")

# ══ 4. System Monitor ════════════════════════════════════════════════════════════════════════════════════════════
sm = code(read("Sysmon.qml"))
ov = code(read("sysmon/SmOverview.qml"))
fn = part(sm, "function iconForKey(")
ok("DesktopEntries.heuristicLookup" in fn, "a program's mark is its app's own icon (its desktop entry)")
ok(re.search(r"if \(ready \|\| ic !== \"\"\) win\.markSeen\[k\] = ic", fn) is not None, "\"no app\" is not remembered before the list of apps has arrived")
planted = fn.replace('if (ready || ic !== "") win.markSeen[k] = ic', "win.markSeen[k] = ic")
ok(planted != fn and re.search(r"if \(ready \|\| ic !== \"\"\) win\.markSeen\[k\] = ic", planted) is None, "the check above catches the fault when it is planted")
lead = around(ov, "id: lead")
ok("smRoot.leadRows" in lead and "w.topRows" in part(ov, "function leadTake()") and "AppSeg" in lead and "smRoot.win.topKind = v" in lead, "the stage lists the page's own rows and carries the CPU / Memory / Disk / GPU switch")
ok('qsTr("BUSIEST NOW")' in lead, "the stage says what it shows")
busy = part(ov, "component Busy:")
ok("bz.page.win.showProcess(bz.p.pid)" in busy and "bz.page.win.openProcMenu(bz.p.pid)" in busy and "page: smRoot" in lead, "a cell opens its program, and its menu, on the page it is handed")
ok("Accessible.role: Accessible.Button" in busy and "activeFocusOnTab: true" in busy and "Qt.Key_Return" in busy and "FocusRing" in busy,
   "a cell is a button for the keyboard and a screen reader")
ok("AppStage.Mark" in busy and "bzMark.known ? bzMark.tint : Theme.swaW" in busy, "a cell's bar is its app's own colour, or the white light")
ok("Theme.stillMotion" in busy, "under Reduce motion a bar does not glide")
ok(re.search(r"id: tcPanel\s+visible: !smRoot\.roomy", ov) is not None and "visible: smRoot.roomy" in lead, "in a short window the stage steps aside and the Top consumers card returns")
ok(len(re.findall(r"onSelected: function \(v\) \{ (?:smRoot\.)?win\.topKind = v; \}", ov)) == 2, "both carry the switch")
ok(re.search(r"AppStage\.Mark \{\s+visible: tr\.width >= \d+", ov) is not None, "in a narrow Top consumers card the mark steps aside: a program's name keeps its place")
ok(re.search(r"\bTimer\s*\{", ov) is None, "the stage adds no clock of its own")
ok("pr.host.procIconOf(pr.name, pr.cmd)" in code(read("sysmon/SmProcesses.qml")), "the process table wears the same marks")
ok("AppStage.Mark" in code(read("sysmon/SmStartup.qml")), "the Startup list wears its apps' marks")
pnl = code(read("sysmon/SmPanel.qml"))
ok("property string markIcon" in pnl and "glyph: pnl.markGlyph" in pnl, "a device card carries its icon-set mark, and a line mark where the set is not installed")
for f, icon_name in (("sysmon/SmStorage.qml", "drive-harddisk"), ("sysmon/SmNetwork.qml", "network-wired"), ("sysmon/SmGpu.qml", "video-display"), ("sysmon/SmPower.qml", "battery")):
    ok('"%s"' % icon_name in code(read(f)), "%s names its device" % f)

# what the monitor's reader already knows and the pages did not say: why a figure is missing (Head, Dec 23 noon)
ok("gp.modelData.clockReason" in code(read("sysmon/SmGpu.qml")), "a graphics card with no clock reading says why")
ok("cpuInfo.freqReason" in code(read("sysmon/SmCpu.qml")), "a processor with no speed reading says why")
ok("temps.hottestReason" in code(read("sysmon/SmThermal.qml")), "a machine with no temperature sensor says why")

# ══ 5. Clock ═════════════════════════════════════════════════════════════════════════════════════════════════════
ck = code(read("ClockApp.qml"))
dome = around(ck, "id: skyDome")
ok("win.cities" in dome and "win.planAt" in dome, "the sky reads the cities and the moment the rows already use")
ok("Theme.lmLive" in dome and "Theme.lmHot" in dome and re.search(r"#[0-9A-Fa-f]{6}\b", dome) is None, "day is the warm light and night the look's accent, both from the look's tokens")
ok("win.worldSel = a[(a.indexOf(win.worldSel) + 1) % a.length]" in dome, "a point selects its city (the next one, where several share it)")
# round 2 (measured in tests/test_t0145_live.py; here only that the three causes are gone from the source)
ok("model: Math.min(smRoot.leadRows.length, smRoot.leadFit)" in lead and "model: skyDome.spots.length" in dome and "model: skyDome.tags.length" in dome,
   "the stage's cells and the sky's points and names are built by number, not rebuilt from a new list at every sample")
ok("heroDetails.x + heroDetails.width" in home and "visible: dots.kind >= 0" in home, "the Store's shelf takes its room from where the buttons end")
ok("Accessible.name" in dome, "a screen reader is told the sky")
ok(re.search(r"\bTimer\s*\{|NumberAnimation on|loops:", dome) is None, "the sky has no clock of its own")
sky = part(ck, "component SkyDot:")
ok("sky.night ? sky.moon : sky.sun" in sky and "property color sun: Theme.lmHot" in sky, "a city's row wears the same two colours")
stage = around(ck, "id: worldStage")
for need, what in (('tip: qsTr("An hour back")', "an hour back"), ('tip: qsTr("An hour forward")', "an hour forward"), ("SetSlider", "the compare slider"),
                   ('mark: qsTr("Now")', "Now"), ("id: secDial", "the seconds")):
    ok(need in stage, "the stage keeps " + what)
ok(ck.count("deep: true") == 3, "the Timers, Stopwatch and Focus dials ask for depth", ck.count("deep: true"))
dial = code(read("ClockDial.qml"))
ok("property bool deep: false" in dial and dial.count("visible: dial.deep") == 2, "the dial draws its depth only where asked")
ok(re.search(r"visible: dial\.deep[^}]*?(Timer|Animation)", dial, re.S) is None, "the depth is drawn once: nothing moves in it")

# ══ 6. Screenshot ════════════════════════════════════════════════════════════════════════════════════════════════
sc = code(read("Screenshot.qml"))
shot = part(sc, "component DeckShot:")
ok("AppStage.Own { id: dsOwn" in shot and "picture: dsPic.image" in shot, "a capture's colour is read from the picture on show")
ok("AppStage.Light" in shot and "tone: dsOwn.tint" in shot, "it lies under the print as a light")
ok("model: ds.newest ? 4 : 0" in shot and "newest: cell.index === 0" in sc, "the newest capture stands in the viewfinder")
strip = around(sc, "id: strip")
ok("AppStage.Plate" in strip, "the captures lie on one sheet of glass")
ok("id: emptyFinder" in strip and 'qsTr("Your last captures stand here")' in strip, "the empty table says so, with a viewfinder")
for need, what in (("Keys.onPressed", "its keys"), ("face.trash(s)", "Delete"), ("hub.copyShot(s)", "Ctrl+C"), ("id: flash", "the shutter flash")):
    ok(need in strip, "the strip keeps " + what)
hubq = code(read("ShotHub.qml"))
cell = part(hubq, "component Cell:")
ok("AppStage.Own { id: cellOwn" in cell and "picture: cellImg" in cell, "Recents wears the same light, read from the thumbnail")

# ══ 7. the words ═════════════════════════════════════════════════════════════════════════════════════════════════
pot = read("i18n/nyxus-shell.pot")
ok('msgid "BUSIEST NOW"' in pot, "the new word is in the catalogue")
for lang, want in (("es", "LOS MÁS ACTIVOS AHORA"), ("fr", "LES PLUS ACTIFS EN CE MOMENT")):
    ok(("BUSIEST NOW\t" + want) in read("i18n/%s.tsv" % lang), "it is translated: " + lang)

print("\n%s: %d failed" % ("PASS" if not fails else "FAIL", fails))
sys.exit(1 if fails else 0)
