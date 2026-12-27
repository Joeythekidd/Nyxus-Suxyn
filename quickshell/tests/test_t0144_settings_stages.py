#!/usr/bin/env python3
"""test_t0144_settings_stages.py [TREE] [--no-live]: twelve Settings pages open on a stage of their own (T-0144).

The pages: Access, Apps, Bluetooth, Browser, Calculator, Control, Logs, Media, Monitor, Notes, Online, Printers.
The kit their stages are built from is one block of inline components in SetHero.qml. A hero that stood under a
page's own stage (Appearance, About, Sound, Network, Wallpaper) folds into it (PRP-0272).

  1. the kit: every part is declared once, in a file qmldir lists, and that file can lend its parts to other files
  2. each of the twelve pages: says it brings its own stage, builds it from the kit under the look it belongs to,
     names it for a screen reader, keeps its older summary for the other look, and uses no type by a name the
     shell cannot resolve (a file beside it that qmldir does not list is NOT a type: the fault this task met)
  3. each stage is its own idea, drawn from the page's real state, and has a face for the missing thing
  4. cheap at rest: no stage and no kit part runs on a clock; Media's once-a-second poke rests with the window
  5. a pressable part is a real control (focus, Space and Enter, a name), and the page's sections can be reached from it
  6. the fold: SetHero finds its page, folds under a page's own stage, and then draws no pool, no plinth and no
     second headline; the five pages are untouched and still hand it the same facts
  7. Qt 6 qmllint reads the thirteen files with no error (the linter is first proved on a planted fault)
  8. live (needs cage and qs; skipped with a note when they are missing or with --no-live): every one of the
     seventeen pages loads in a sealed headless session, the twelve show one stage and no hero, the five show
     their hero folded, and none of the files writes a type or script error. The session's PATH starts with this
     test's own stand-ins (STAND_INS): a page that is loaded starts its probes, and the real scanimage aborts in a
     sealed session, which shows a crash notice to whoever sits at the computer. No real tool of that kind is run,
     and the scanner search is not started at all (the session's system bus address points nowhere).
  10. things carry their own colour (the owner, Dec 23): the kit reads it from the thing's own picture or takes the
     colour the thing reports, and never picks one; the pages that show apps, devices, inks, accounts and a song
     use it; the default apps' marks are as large as in 1.0
  9. the Printers page looks for scanners only where the system bus this session would use is really there (the
     page's own command is run with a stand-in scanner: bus missing, bus present, another kind of address), and
     it switches core files off before the search

Exit 0 = all pass."""
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time

sys.dont_write_bytecode = True

ARGS = [a for a in sys.argv[1:] if not a.startswith("--")]
LIVE = "--no-live" not in sys.argv[1:]
ROOT = os.path.abspath(ARGS[0] if ARGS else os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
KIT = "SetHero.qml"
PARTS = ["Stage", "Lamp", "Tag", "Words", "Pill", "Figure", "Key", "Rule", "Plate", "Meter", "Bar", "Trace", "Own", "Light", "Mark"]
# page -> (the state its scene is drawn from, the words that prove its missing-thing face)
PAGES = {
    "SetPageAccess.qml": (["page.textScale", "page.aidsOn", "page.reduced", "page.contrast"], ["page.aidsOn"]),
    "SetPageApps.qml": (["page.allRoles", "page.appFor(", "page.rolesSet", "page.installed"], ["page.bayKnown", "page.rolesOpen"]),
    "SetPageBluetooth.qml": (["page.links", "page.idle", "page.nearby", "page.lowestPct"], ["page.hasAdapter", "page.on"]),
    "SetPageBrowser.qml": (["page.vDarkUi", "page.themed", "page.isDefault", "page.storeNow"], ["page.hasBrowser", "page.probed"]),
    "SetPageCalculator.qml": (["page.bigAnswer", "page.sineAnswer", "page.degrees", "page.digits"], ["page.keepsTape"]),
    "SetPageControl.qml": (["Sys.cpuTempC", "page.swing", "page.warnC", "page.railAt("], ["page.hasTemp"]),
    "SetPageLogs.qml": (["page.strip", "page.errorsSinceBoot", "page.warnCount"], ["page.hasJournal", "page.journalRead"]),
    "SetPageMedia.qml": (["Sys.playerTitle", "Sys.playerArtist", "page.trackFrac", "page.trackAt"], ["Sys.playerHasTrack"]),
    "SetPageMonitor.qml": (["Sys.histCpu", "Sys.histMem", "page.cpuAlert", "page.memAlert"], ["stage.awake"]),
    "SetPageNotes.qml": (["page.editsPerDay", "page.wordsTotal", "page.typePx", "page.markdown"], ["page.notesKnown", "page.notesFailed"]),
    "SetPageOnline.qml": (["page.accounts", "page.calendarCount"], ["page.accounts.length === 0"]),
    "SetPagePrinters.qml": (["page.supplies", "page.subjectJobs", "page.printers", "page.lowestInk"], ["page.printReady", "page.cupsUp"]),
}
FOLDED = ["SetPageAppearance.qml", "SetPageAbout.qml", "SetPageSound.qml", "SetPageNetwork.qml", "SetPageWallpaper.qml"]
# what a loaded page may start, and what stands in for it in the live part (first in PATH, so the real one is never
# run): the scanner search finds nothing; every other tool answers "no" and does nothing
STAND_INS = {"scanimage": "exit 0"}
for _n in ("lpstat lpinfo lpadmin cupsctl bluetoothctl rfkill nmcli busctl gsettings hyprctl notify-send nyxus-chromium nyxus-mono-audio "
           "nyxus-publish-look nyxus-qt-look nyxus-shader pgrep pkexec pkill powerprofilesctl run0 setsid sudo systemctl wl-copy xdg-open").split():
    STAND_INS[_n] = "exit 1"
fails = 0


def ok(cond, what, extra=""):
    global fails
    if not cond:
        fails += 1
    print(("ok    " if cond else "FAIL  ") + what + ("" if cond or not extra else ": " + str(extra)[:900]))
    return bool(cond)


def read(name):
    with open(os.path.join(ROOT, name), encoding="utf-8") as fh:
        return fh.read()


def scrub(src):
    """The source with comments blanked and the inside of strings blanked; offsets and lines are kept."""
    out, i, n = list(src), 0, len(src)
    while i < n:
        c = src[i]
        if c == "/" and i + 1 < n and src[i + 1] == "/":
            j = src.find("\n", i)
            j = n if j < 0 else j
            out[i:j] = " " * (j - i)
            i = j
        elif c == "/" and i + 1 < n and src[i + 1] == "*":
            j = src.find("*/", i + 2)
            j = n if j < 0 else j + 2
            out[i:j] = [ch if ch == "\n" else " " for ch in src[i:j]]
            i = j
        elif c in "\"'`":
            j = i + 1
            while j < n and src[j] != c:
                j += 2 if src[j] == "\\" else 1
            out[i + 1:j] = [ch if ch == "\n" else " " for ch in src[i + 1:j]]
            i = j + 1
        else:
            i += 1
    return "".join(out)


def block(src, bare, start):
    """The text of the { } block that opens at or after `start` (matched on the scrubbed source)."""
    a = bare.find("{", start)
    if a < 0:
        return ""
    depth = 0
    for j in range(a, len(bare)):
        if bare[j] == "{":
            depth += 1
        elif bare[j] == "}":
            depth -= 1
            if depth == 0:
                return src[start:j + 1]
    return ""


def no_comments(src):
    """Comments blanked, strings kept (for reading what the code says)."""
    bare, out = scrub(src), list(src)
    for m in re.finditer(r"//[^\n]*|/\*.*?\*/", src, re.S):
        if bare[m.start():m.end()].strip() == "":      # a real comment is blank in the scrubbed text
            out[m.start():m.end()] = [ch if ch == "\n" else " " for ch in src[m.start():m.end()]]
    return "".join(out)


def qmldir_types():
    names = set()
    for line in read("qmldir").splitlines():
        t = line.split()
        if t and not t[0].startswith("#") and t[-1].endswith((".qml", ".js")):
            names.add(t[1] if t[0] in ("singleton", "internal") else t[0])
    return names


# ── 1. the kit ───────────────────────────────────────────────────────────────────────────────────
print("== 1. the kit is one block, in a file the shell knows by name")
kit_src = read(KIT)
kit_bare = scrub(kit_src)
kit_code = no_comments(kit_src)
LISTED = qmldir_types()
ok("SetHero" in LISTED, "qmldir lists SetHero, so SetHero.<Part> resolves from any file")
declared = re.findall(r"^\s*component\s+(\w+)\s*:", kit_bare, re.M)
ok(sorted(declared) == sorted(PARTS), "SetHero.qml declares each kit part exactly once", declared)
ok("ComponentBehavior" not in kit_bare, "SetHero.qml is not bound: a bound file cannot lend an inline component to another file")
part_src = {}
for p in PARTS:
    m = re.search(r"^\s*component\s+%s\s*:" % p, kit_bare, re.M)
    part_src[p] = no_comments(block(kit_src, kit_bare, m.start())) if m else ""
ok(all(len(v) > 80 for v in part_src.values()), "each kit part has a body")
copies = [n for n in sorted(os.listdir(ROOT)) if re.match(r"SetStage\w*\.qml$", n) and "component " in scrub(read(n))
          or re.match(r"SetStage\w*\.qml$", n) and len(read(n).splitlines()) > 12]
ok(not copies, "no second copy of the kit: a SetStage*.qml file is at most an alias of a SetHero part", copies)
lit = re.findall(r"#[0-9a-fA-F]{3,8}\b|Qt\.rgba\(|\"(?:white|black|yellow|grey|gray)\"", "".join(part_src.values()))
ok(not lit, "the kit writes no colour of its own: every ink is a Theme token", lit)
ok("MbPool" not in "".join(part_src.values()), "the kit draws no pool: a stage is printed on the window's one glass")

# ── 2. the twelve pages ──────────────────────────────────────────────────────────────────────────
print("== 2. each page brings its own stage, built from the kit")
QT_NAMES = set("""Item Rectangle Text Row Column Flow Grid Repeater Loader Timer Canvas Image MouseArea Connections Component
QtObject Behavior NumberAnimation ColorAnimation SequentialAnimation ParallelAnimation PauseAnimation PropertyAnimation
ScriptAction Gradient GradientStop RowLayout ColumnLayout GridLayout Layout Process StdioCollector SplitParser FileView
HoverHandler TapHandler DragHandler WheelHandler Keys Accessible Qt Math JSON String Number Array Object Date RegExp
Binding ListView Flickable TextInput TextEdit Shortcut FocusScope Window Font Easing Transition State PropertyChanges
Animation Scale Rotation Translate Shape ShapePath PathArc PathLine PathMove ListModel ListElement Instantiator
Bluetooth BluetoothAdapter BluetoothDevice BluetoothDeviceState Quickshell Pipewire PwObjectTracker Variants
IpcHandler Scope ShellRoot FloatingWindow DesktopEntries LayoutMirroring OpacityAnimator Infinity NaN Error
Promise Symbol Boolean Function Set Map Intl Text KeyNavigation InputMethod Screen Locale""".split())
stage_of = {}
for name in PAGES:
    src = read(name)
    bare = scrub(src)
    code = no_comments(src)
    ok(re.search(r"^\s*ownStage:\s*true\b", bare, re.M), name + " says it brings its own stage (ownStage: true)")
    m = re.search(r"Loader\s*\{[^{}]*?sourceComponent:\s*SetHero\.Stage\s*\{", bare, re.S)
    if not ok(m, name + " opens on a Loader whose component is SetHero.Stage"):
        stage_of[name] = ""
        continue
    head = bare[m.start():m.end()]
    ok(re.search(r"active:\s*Theme\.mxBleed\b", head) and re.search(r"visible:\s*active\b", head),
       name + ": the stage exists only under the look it belongs to, and leaves no gap otherwise")
    first = re.search(r"^    (?:Loader|Set[A-Z]\w*)\s*\{", bare[bare.find("ownStage"):], re.M)
    ok(first and first.start() + bare.find("ownStage") == m.start() - len(re.match(r"\s*", bare[bare.rfind("\n", 0, m.start()) + 1:m.start()]).group(0)),
       name + ": the stage is the first thing in the page's body")
    stage = block(code, bare, bare.find("SetHero.Stage", m.start()))
    stage_of[name] = stage
    ok(re.search(r"\bname:\s*qsTr\(", stage), name + ": the stage has a translated name for a screen reader")
    used = set(re.findall(r"\bSetHero\.(\w+)\s*\{", scrub(stage)))
    ok(used and used <= set(PARTS), name + ": every SetHero.<Part> it uses is a declared kit part", sorted(used - set(PARTS)))
    old = re.search(r"SetInstGeneric\s*\{", bare)
    ok(old and re.search(r"visible:\s*!Theme\.mxBleed\b", block(src, bare, old.start())),
       name + ": the older summary is kept for the other look and steps back under this one")
    names = set(re.findall(r"(?<![.\w])([A-Z]\w*)\s*\{", bare)) | set(re.findall(r"(?<![.\w])([A-Z]\w*)\.[A-Z]\w*\s*\{", bare))
    unknown = sorted(n for n in names if n not in LISTED and n not in QT_NAMES
                     and (os.path.exists(os.path.join(ROOT, n + ".qml")) or n.startswith(("Set", "Mb", "Nyx"))))
    ok(not unknown, name + ": every shell type it names is listed in qmldir (a file beside it is not enough)", unknown)

# ── 3. its own idea, from real state ─────────────────────────────────────────────────────────────
print("== 3. each stage is its own idea, drawn from what the page really holds")


def shape(stage):
    """A stage with its words and numbers taken out: two stages with the same shape are one hero with other words."""
    s = scrub(stage)
    s = re.sub(r"\b(page|Sys|Prefs|SettingsStore|Theme)\.\w+", "X", s)
    s = re.sub(r"\d+(\.\d+)?", "0", s)
    return re.sub(r"\s+", "", s)


shapes = {n: shape(s) for n, s in stage_of.items() if s}
twins = [(a, b) for a in shapes for b in shapes if a < b and shapes[a] == shapes[b]]
ok(len(shapes) == len(PAGES) and not twins, "no two stages share a shape", twins)


def tokens(stage):
    return set(re.findall(r"\b(?:page|Sys)\.\w+", stage))


for name, (state, missing) in PAGES.items():
    stage = stage_of.get(name, "")
    lost = [t for t in state if t not in stage]
    ok(stage and not lost, name + ": the scene reads the page's own state", lost)
    lost = [t for t in missing if t not in stage]
    ok(stage and not lost, name + ": the missing thing has a face of its own", lost)
    own = tokens(stage) - set().union(*[tokens(s) for n, s in stage_of.items() if n != name]) - {"page.reveal"}
    ok(len(own) >= 2, name + ": at least two readings on its stage are on no other stage", sorted(own))
    made_up = re.findall(r"\b(?:value|title|sub|caption):\s*\"[^\"]*\d[^\"]*\"", stage)
    ok(not made_up, name + ": no reading on the stage is written in by hand", made_up)
calc = no_comments(read("SetPageCalculator.qml"))
ok(re.search(r"Eng\.format\(", calc) and re.search(r"readonly property string bigAnswer:[^\n]*page\.shown\(", calc)
   and re.search(r"readonly property string sineAnswer:[^\n]*page\.shown\(", calc),
   "Calculator: the two answers on its display are worked out by the calculator's own engine with the chosen settings")

# ── 4. cheap at rest ─────────────────────────────────────────────────────────────────────────────
print("== 4. nothing runs on a clock")
for name, stage in stage_of.items():
    busy = re.findall(r"\bTimer\s*\{|\bProcess\s*\{|loops:\s*Animation\.Infinite|\bFrameAnimation\b|NumberAnimation\s+on\b", scrub(stage))
    ok(stage and not busy, name + ": its stage starts no timer, no process and no endless animation", busy)
    durs = re.findall(r"duration:\s*([^;\n}]+)", stage)
    ok(all("Theme." in d for d in durs), name + ": every move on its stage takes a Theme time (Reduce motion makes it a step)", durs)
for p, body in part_src.items():
    b = scrub(body)
    ok("Animation.Infinite" not in b and "FrameAnimation" not in b, "kit %s has no endless animation" % p)
    durs = re.findall(r"duration:\s*([^;\n}]+)", body)
    ok(all("Theme." in d for d in durs), "kit %s: every move takes a Theme time" % p, durs)
    timers = [block(body, b, m.start()) for m in re.finditer(r"\bTimer\s*\{", b)]
    ok(all("_done" in t and ".visible" in t for t in timers) and len(timers) <= (1 if p == "Trace" else 0),
       "kit %s holds no clock%s" % (p, " but the one that repeats a lost paint and then rests" if p == "Trace" else ""), timers)
st = part_src["Stage"]
ok(re.search(r"readonly property bool shown:[^\n]*Window\.window[^\n]*\.visible", st), "a stage knows when its window is really on screen")
ok(re.search(r"readonly property bool awake:[^\n]*shown[^\n]*!Theme\.stillMotion[^\n]*!Sys\.ambientSaving", st),
   "a stage is awake only on screen, with motion wanted and the computer not saving power")
media = no_comments(read("SetPageMedia.qml"))
ok(re.search(r"running:\s*Sys\.playerPlaying\s*&&\s*page\.stageShown\b", media) and "page.stageShown = stage.shown" in media.replace("  ", " "),
   "Media: the once-a-second position read rests while the window is hidden")
mon = stage_of.get("SetPageMonitor.qml", "")
ok(re.search(r"visible:\s*stage\.awake\b", mon) and re.search(r"visible:\s*!stage\.awake\b", mon),
   "System Monitor: the moving scope gives way to two still meters when a stage may not move")

# ── 5. real controls ─────────────────────────────────────────────────────────────────────────────
print("== 5. what can be pressed is a real control")
for p in ("Pill", "Key"):
    b = part_src[p]
    ok("activeFocusOnTab" in b and re.search(r"Accessible\.role:[^\n]*Accessible\.Button", b) and "Accessible.name" in b
       and "Keys.onPressed" in b and "Qt.Key_Space" in b and "Qt.Key_Return" in b and "Qt.Key_Enter" in b
       and "FocusRing" in b and "Accessible.onPressAction" in b and "TapHandler" in b,
       "kit %s: Tab reaches it, Space and Enter press it, it has a name, a role and a focus ring" % p)
_pill = part_src["Pill"]
ok(re.search(r"property real limit:\s*pill\.parent instanceof Flow && pill\.parent\.width > 0 \? pill\.parent\.width : 0", _pill)
   and re.search(r"\n\s*width:\s*pill\.limit > 0 \? Math\.min\(pill\.implicitWidth, pill\.limit\) : pill\.implicitWidth", _pill)
   and _pill.count("elide: Text.ElideRight") == 2 and re.search(r"Accessible\.name:[^\n]*pill\.label[^\n]*pill\.value", _pill),
   "kit Pill: it is never wider than the Flow it stands in, what does not fit is cut with an ellipsis, and its whole text stays its name")
ok(re.search(r"Accessible\.name:\s*stage\.name", part_src["Stage"]), "a stage tells a screen reader its name")
ok(re.search(r"Accessible\.role:\s*Accessible\.Heading", part_src["Words"]), "the stage's title is its heading")
for name, stage in stage_of.items():
    goes = re.findall(r"page\.reveal\((\w+)\)", stage)
    src = scrub(read(name))
    lost = sorted(set(g for g in goes if not re.search(r"\bid:\s*%s\b" % g, src)))
    ok(not lost, name + ": every section a pill opens is a section the page has", lost)
BUTTONS = {
    "SetPageAccess.qml": ['Bus.openSettings("fonts")', 'Bus.openSettings("cursor")', 'Bus.openSettings("keyboard")'],
    "SetPageApps.qml": ['qsTr("Find & install apps")', 'qsTr("Startup apps")', 'qsTr("Open the Store")'],
    "SetPageBluetooth.qml": ['qsTr("Turn Bluetooth on")', 'qsTr("Look for devices")', 'qsTr("Stop looking")', 'qsTr("Sound settings")'],
    "SetPageBrowser.qml": ['qsTr("Open browser")', "page.openBrowser("],
    "SetPageCalculator.qml": ['qsTr("Open Calculator")'],
    "SetPageControl.qml": ['qsTr("Open Hardware")'],
    "SetPageMedia.qml": ['qsTr("Open Media")'],
    "SetPageMonitor.qml": ['qsTr("Open System Monitor")'],
    "SetPageNotes.qml": ['qsTr("Open Notes")'],
}
for name, want in BUTTONS.items():
    lost = [w for w in want if w not in stage_of.get(name, "")]
    ok(not lost, name + ": the actions its hero had are on its stage", lost)

# ── 6. the fold ──────────────────────────────────────────────────────────────────────────────────
print("== 6. a hero under a page's own stage folds into it")
root = kit_code[:kit_code.find("component Stage")]
ok(re.search(r"property SetPage hostPage\b", root) and "instanceof SetPage" in root, "SetHero finds the page it is on")
m = re.search(r"readonly property bool folded:([^\n]*\n[^\n]*)", root)
ok(m and ".ownStage" in m.group(1) and "stageCard !== hero" in m.group(1),
   "it folds on a page that brings its own stage, and never when it is that stage itself")
ok(not re.search(r"MbPool\s*\{[^\n]*kind:\s*\"tile\"", root) and re.search(r"BoardFrame\s*\{\s*anchors\.fill:\s*parent;\s*capH:\s*20;\s*title:\s*!hero\.folded\s*\?", root),
   "folded or not, it draws no pool: it wears the Board's frame, like the sections under it (T-0218)")
ok(re.search(r"visible:\s*!hero\.folded\s*&&\s*\(hero\.art !== \"\"\s*\|\|\s*hero\.artItem !== null\)", root), "folded, it draws no plinth")
ok(re.search(r"active:\s*hero\.artItem !== null && hero\.visible && !hero\.folded", root), "folded, the page's own picture is not built a second time")
ok(re.search(r"visible:\s*hero\.showTitle && !hero\.folded", root) and re.search(r"title:[^\n]*hero\.showTitle \? hero\.title", root),
   "folded, its name is the word in its frame's line, not a second headline (T-0218)")
ok(re.search(r"readonly property bool titleSaid:\s*hero\.folded &&", root) and re.search(r"readonly property bool statusSaid:\s*hero\.folded &&", root)
   and re.search(r"visible:\s*hero\.showTitle\b", root) and re.search(r"visible:\s*hero\.showStatus && !head\.stacked", root),
   "folded, a name or a state the stage already prints is not said again; unfolded, both are always shown")
hear = re.search(r"Timer\s*\{\s*id:\s*hear;([^}]*)\}", root)
ok(hear and "repeat" not in hear.group(1) and re.search(r"interval:\s*0\b", hear.group(1)) and "running" not in hear.group(1)
   and re.search(r"onTitleChanged:[^\n]*hear\.restart\(\)", root) and "Qt.callLater" not in root,
   "it reads the stage's words when its own change: one shot that dies with the hero, never a repeating clock and never a call left behind")
for keep in ("grid", "liveCol", "acts"):
    b = block(root, scrub(root), root.find("id: " + keep) - 60)
    ok("folded" not in b, "folded or not, the %s stay exactly as they are" % {"grid": "readings", "liveCol": "live controls", "acts": "actions"}[keep])
ok(not re.search(r"SetPage(Appearance|About|Sound|Network|Wallpaper)|\"(appearance|about|sound|network|wallpaper)\"", root),
   "the fold knows no page by name: any page with a stage of its own gets it")
for name in FOLDED:
    src = scrub(read(name))
    ok(re.search(r"^\s*ownStage:\s*true\b", src, re.M) and re.search(r"sourceComponent:\s*SetHero\s*\{", src), name + " has a stage of its own and a hero: the fold applies to it")

# ── 7. the linter ────────────────────────────────────────────────────────────────────────────────
print("== 7. Qt 6 qmllint")
LINT = "/usr/lib/qt6/bin/qmllint"
if not os.path.exists(LINT):
    LINT = shutil.which("qmllint6") or ""
if not LINT:
    print("skip  no Qt 6 qmllint on this machine")
else:
    def errors(path):
        r = subprocess.run([LINT, path], capture_output=True, text=True, cwd=ROOT)
        found = [l for l in (r.stdout + r.stderr).splitlines() if re.match(r"\s*Error\b", l) or "error:" in l.lower()[:40]]
        return found or (["exit %d" % r.returncode] if r.returncode != 0 else [])

    scratch = tempfile.mkdtemp(prefix="t0144-lint-")          # never inside the tree under test
    try:
        bad = os.path.join(scratch, "Planted.qml")
        with open(bad, "w", encoding="utf-8") as fh:
            fh.write("import QtQuick\nItem { width: }\n")
        ok(errors(bad), "the linter reports a planted syntax fault")
    finally:
        shutil.rmtree(scratch)
    for name in [KIT] + list(PAGES):
        e = errors(os.path.join(ROOT, name))
        ok(not e, "qmllint: no error in " + name, e[:4])

# ── 8. live ──────────────────────────────────────────────────────────────────────────────────────
print("== 8. the pages load for real, in a sealed headless session")
PROBE = r"""
import Quickshell
import QtQuick
ShellRoot {
    FloatingWindow {
        id: w
        visible: true
        implicitWidth: 1000; implicitHeight: 700
        property var files: %s
        property int i: 0
        property int phase: 0
        Loader { id: ld; anchors.fill: parent }
        function count(it, depth, acc) {
            if (!it || depth > 40) return;
            if (it.isSetStage === true && it.visible) acc.stages++;
            if (it.isSetHero === true && it.visible) { acc.heroes++; if (it.folded === true) acc.folded++; }
            var k = it.children;
            for (var j = 0; k && j < k.length; j++) w.count(k[j], depth + 1, acc);
        }
        Timer {
            interval: 450; running: true; repeat: true
            onTriggered: {
                if (w.phase === 1) {
                    var acc = { stages: 0, heroes: 0, folded: 0 };
                    w.count(ld.item, 0, acc);
                    console.log("T0144 " + w.files[w.i] + " status=" + ld.status + " bleed=" + Theme.mxBleed + " own=" + (ld.item ? ld.item.ownStage : "-")
                                + " stages=" + acc.stages + " heroes=" + acc.heroes + " folded=" + acc.folded);
                    w.i++; w.phase = 0;
                    return;
                }
                if (w.i >= w.files.length) { Qt.quit(); return; }
                ld.setSource(Qt.resolvedUrl(w.files[w.i]), {});
                w.phase = 1;
            }
        }
    }
}
"""
# scripts/run-tests.sh puts stand-ins first on PATH for system tools, qs among them (each prints TRIPWIRE, exits 97). This sealed run needs the
# REAL cage and qs, taken by full path past a stand-in: the rule of tests/test_p1t8_bar_live_stage.py and tests/test_p0_bar_visual_fix.py.
def real(tool):
    for d in os.environ.get("PATH", "/usr/bin").split(os.pathsep):
        p = os.path.join(d or ".", tool)
        try:
            if os.path.isfile(p) and os.access(p, os.X_OK) and b"TRIPWIRE" not in open(p, "rb").read(256):
                return p
        except OSError:
            pass
    return None


cage, qs = real("cage"), real("qs")
if not LIVE:
    print("skip  --no-live")
elif not cage or not qs:
    print("skip  cage and qs are needed for the live part (cage: %s, qs: %s)" % (bool(cage), bool(qs)))
else:
    base = os.environ.get("TMPDIR") or os.path.expanduser("~/.nyxus/agent-state/scratch")
    work = tempfile.mkdtemp(prefix="t0144-live-", dir=base if os.path.isdir(base) else None)
    run = None
    for d in ("/tmp", tempfile.gettempdir(), "/dev/shm"):          # the session socket needs a short path: the first that can be written
        try:
            run = tempfile.mkdtemp(prefix="t0144x", dir=d)
            break
        except OSError:
            continue
    try:
        tree = os.path.join(work, "tree")
        shutil.copytree(ROOT, tree, ignore=shutil.ignore_patterns(".git", "__pycache__", "*.bak*", "t0144-*"))
        files = list(PAGES) + FOLDED
        with open(os.path.join(tree, "t0144-probe.qml"), "w", encoding="utf-8") as fh:
            fh.write(PROBE % repr(files).replace("'", '"'))
        home = os.path.join(work, "home")
        os.makedirs(os.path.join(home, ".config", "nyxus"))
        with open(os.path.join(home, ".config", "nyxus", "settings.json"), "w", encoding="utf-8") as fh:
            fh.write('{"schema_version":5,"look_set":"ice"}')
        os.chmod(run, 0o700)
        stand = os.path.join(work, "stand-ins")
        os.makedirs(stand)
        for tool, body in STAND_INS.items():
            with open(os.path.join(stand, tool), "w", encoding="utf-8") as fh:
                fh.write("#!/bin/sh\n# test stand-in (test_t0144_settings_stages.py): the real tool is never run from this test\n"
                         "echo %s >> \"$T0144_CALLS\"\n%s\n" % (tool, body))
            os.chmod(os.path.join(stand, tool), 0o755)
        calls = os.path.join(work, "calls.txt")
        path = stand + os.pathsep + os.environ.get("PATH", "/usr/bin")
        ok(all(shutil.which(t, path=path) == os.path.join(stand, t) for t in STAND_INS),
           "the session finds this test's stand-ins first: no real scanner, printer, radio or root tool is run")
        env = {"LANG": "C.UTF-8", "QML_XHR_ALLOW_FILE_READ": "1", "PATH": path, "T0144_CALLS": calls, "HOME": home, "XDG_RUNTIME_DIR": run,
               "PYTHONDONTWRITEBYTECODE": "1", "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/t0144-system-bus", "WLR_BACKENDS": "headless",
               "WLR_LIBINPUT_NO_DEVICES": "1", "WLR_RENDERER": "pixman", "NYXUS_LOOK": "ice", "QT_QPA_PLATFORM": "wayland"}
        r = subprocess.run(["timeout", "-k", "5", "90", cage, "--", qs, "-p", os.path.join(tree, "t0144-probe.qml")],
                           env=env, capture_output=True, text=True, stdin=subprocess.DEVNULL)
        log = re.sub(r"\x1b\[[0-9;]*m", "", r.stdout + r.stderr)
        rows = dict(re.findall(r"T0144 (\S+) (status=.*)", log))
        ok(len(rows) == len(files), "all %d pages reported" % len(files), "got %d, rc %d\n%s" % (len(rows), r.returncode, log[-1500:]))
        ok(rows and all("bleed=true" in v for v in rows.values()), "the session wears the look the stages belong to")
        for name in PAGES:
            v = rows.get(name, "")
            ok("status=1 " in v and "own=true" in v and "stages=1 " in v and "heroes=0 " in v, name + " loads and shows one stage and no hero", v)
        for name in FOLDED:
            v = rows.get(name, "")
            m = re.search(r"heroes=(\d+) folded=(\d+)", v)
            ok("status=1 " in v and "own=true" in v and m and int(m.group(1)) >= 1 and m.group(1) == m.group(2), name + " loads and its hero is folded", v)
        mine = "|".join(re.escape(n) for n in [KIT] + list(PAGES)) + r"|SetStage\w*\.qml"
        fatal = [l for l in log.splitlines() if re.search(mine, l)
                 and re.search(r"is not a type|neither a type|unavailable|ReferenceError|TypeError|is not defined|Cannot assign|Unable to assign|Binding loop|Cannot instantiate", l)]
        ok(not fatal, "none of the thirteen files writes a type or script error while loading", sorted(set(fatal))[:6])
        called = open(calls, encoding="utf-8").read().split() if os.path.exists(calls) else []
        ok("scanimage" not in called, "the session's system bus address points nowhere: the Printers page did not start the scanner search at all", sorted(set(called)))
    finally:
        shutil.rmtree(work, ignore_errors=True)
        if run:
            shutil.rmtree(run, ignore_errors=True)

# ── 9. the scanner search ────────────────────────────────────────────────────────────────────────
print("== 9. the scanner search runs only where its system bus is")
prn = no_comments(read("SetPagePrinters.qml"))
m = re.search(r"id:\s*scanProc\b.*?command:\s*\[\s*\"sh\",\s*\"-c\",(.*?)\]\s*\n\s*stdout:", prn, re.S)
cmd = "".join(re.findall(r"'((?:[^'\\]|\\.)*)'", m.group(1))).replace("\\\\", "\\") if m else ""
guard, limit, run_at = cmd.find('[ -S "$b" ] ||'), cmd.find("ulimit -c 0"), cmd.find("timeout -k 2 40 scanimage")
ok(0 <= guard < limit < run_at, "scanimage runs only after the system bus is found, and with core files switched off", (guard, limit, run_at))
if not shutil.which("sh") or not cmd:
    ok(bool(cmd), "the scanner search command is read from the page")
else:
    import socket
    work9 = tempfile.mkdtemp(prefix="t0144-scan-")
    try:
        with open(os.path.join(work9, "scanimage"), "w", encoding="utf-8") as fh:
            fh.write("#!/bin/sh\necho called >> \"$T0144_SCAN\"\nprintf 'escl:x\\tHP\\tOne\\tscanner\\n'\n")
        os.chmod(os.path.join(work9, "scanimage"), 0o755)
        bus = os.path.join(work9, "bus")
        srv = socket.socket(socket.AF_UNIX)
        srv.bind(bus)

        def search(address):
            mark = os.path.join(work9, "mark")
            if os.path.exists(mark):
                os.remove(mark)
            env = {"PATH": work9 + os.pathsep + "/usr/bin:/bin", "T0144_SCAN": mark, "LANG": "C.UTF-8"}
            if address is not None:
                env["DBUS_SYSTEM_BUS_ADDRESS"] = address
            r = subprocess.run(["sh", "-c", cmd], env=env, cwd=work9, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, timeout=60)
            return os.path.exists(mark), r.stdout, r.returncode

        ran, out, rc = search("unix:path=" + os.path.join(work9, "no-bus-here"))
        ok(not ran and re.search(r"^#failed$", out, re.M) and rc == 0, "bus address points nowhere: the scanner is not started, and the page hears 'did not finish'", (ran, out, rc))
        ran, out, rc = search("unix:path=" + bus)
        ok(ran and "escl:x\tHP\tOne\tscanner" in out and "#failed" not in out, "bus is there: the search runs and its rows reach the page", (ran, out, rc))
        ran, out, rc = search("unix:path=" + bus + ",guid=00;unix:path=/nonexistent")
        ok(ran, "an address with more parts is read by its first path", (ran, out, rc))
        ran, out, rc = search("unix:abstract=t0144-none")
        ok(ran, "an address the page cannot check (not a path) does not stop the search", (ran, out, rc))
        ran, out, rc = search(None)
        ok(ran == os.path.exists("/run/dbus/system_bus_socket"), "no address set: the usual system bus decides", (ran, out, rc))
        srv.close()
    finally:
        shutil.rmtree(work9, ignore_errors=True)

# ── 10. things carry their own colour ────────────────────────────────────────────────────────────
print("== 10. things carry their own colour")
own, light, mark = part_src["Own"], part_src["Light"], part_src["Mark"]
ok("getImageData" in own and "drawImage(" in own and re.search(r"own\.tint\s*=\s*own\.lift\(", own),
   "Own reads the colour out of the thing's picture")
ok(re.search(r"property string given\b", own) and "own.of(own.given)" in own and "Qt.color(hex)" in own, "Own takes a colour the thing reports itself (an ink, a calendar)")
ok(len(re.findall(r"Qt\.hsva\(", own)) == 1 and not re.findall(r"Qt\.hsva\(|Qt\.hsla\(|Qt\.color\(", light + mark + "".join(v for k, v in part_src.items() if k not in ("Own",))),
   "only Own makes a colour, in one place (lift), and from what it read: no part picks a hue")
ok(re.search(r"property color tint:\s*own\.rest\b", own) and re.search(r"property color rest:\s*Theme\.swaW\b", own),
   "until a colour is read, and for a picture without one, it is the white light")
ok("Timer" not in scrub(own) and re.search(r"opacity:\s*0\b", own), "Own holds no clock and draws nothing")
ok(re.search(r"component Light:\s*MxGlow\b", no_comments(kit_src)) and re.search(r"Theme\.mxGlowA\s*>\s*0", light),
   "the soft light is the shell's one still glow, and is gone under Reduce transparency")
ok("SetAppIcon" in mark and re.search(r"Own\s*\{[^}]*LookIcons\.path\(mark\.icon\)", mark), "Mark draws the icon set's own mark and reads its colour from that same file")
USES = {"SetPageApps.qml": [r"SetHero\.Own\s*\{[^}]*socket\.app\.icon", r"SetHero\.Light\s*\{"],
        "SetPageBluetooth.qml": [r"SetHero\.Own\s*\{[^}]*linkDot\.modelData\.icon", r"SetHero\.Own\s*\{[^}]*idleDot\.modelData\.icon"],
        "SetPageBrowser.qml": [r"SetHero\.Mark\s*\{[^}]*icon:\s*\"chromium\""],
        "SetPageCalculator.qml": [r"SetHero\.Mark\s*\{[^}]*icon:\s*\"nyxus-calculator\""],
        "SetPageControl.qml": [r"SetHero\.Mark\s*\{[^}]*icon:\s*\"nyxus-control\""],
        "SetPageMedia.qml": [r"SetHero\.Own\s*\{[^}]*source:\s*deck\.art\b", r"SetHero\.Mark\s*\{[^}]*icon:\s*\"nyxus-media\"", r"trackArtUrl"],
        "SetPageMonitor.qml": [r"SetHero\.Mark\s*\{[^}]*icon:\s*\"nyxus-sysmon\""],
        "SetPageNotes.qml": [r"SetHero\.Mark\s*\{[^}]*icon:\s*\"nyxus-notes\""],
        "SetPageOnline.qml": [r"SetHero\.Own\s*\{[^}]*given:\s*page\.calHue\("],
        "SetPagePrinters.qml": [r"SetHero\.Own\s*\{[^}]*given:[^}]*supply\.cols\[0\]", r"marker-colors", r"inks:\s*supply\.many\s*\?\s*supply\.cols\.map\("]}
for name, wants in USES.items():
    code = no_comments(read(name))
    lost = [w for w in wants if not re.search(w, code, re.S)]
    ok(not lost, name + ": the things it shows carry their own colour", lost)
    picked = re.findall(r"Qt\.hsva\(|Qt\.hsla\(|Qt\.rgba\(", stage_of.get(name, ""))
    ok(not picked, name + ": its stage picks no colour of its own", picked)
apps = stage_of.get("SetPageApps.qml", "")
m = re.search(r"SetAppIcon\s*\{[^}]*?size:\s*(\d+)", apps, re.S)
ok(m and int(m.group(1)) >= 44, "Apps & defaults: an app's mark in its socket is at least as large as the 44 dots it had in 1.0", m.group(1) if m else "")
ok(not re.search(r"swaWarnMi[^\n]*socket\.set_", apps), "Apps & defaults: the node of a default app is the app's colour, not one copper dot for all")

# ── 11. the printer's ink: several colours in one cartridge, how old a level is, what is wrong ─────
print("== 11. Printers: a three-colour cartridge is one bar, a kept level says its age, the printer itself is asked, faults come first")
# the head's values, from a real printer (Dec 23): one level and three colours in one value
NAMES, COLORS, LEVELS = "tri-color cartridge,black cartridge", "#00FFFF#FF00FF#FFFF00,#000000", "10,30"
prn_raw = read("SetPagePrinters.qml")
prn = no_comments(prn_raw)


def template(src, start):
    """The text of the JS template literal that follows `start`, as the shell gets it."""
    a = src.index("`", src.index(start)) + 1
    b = src.index("`", a)
    return re.sub(r"\\(.)", lambda m: {"n": "\n", "t": "\t"}.get(m.group(1), m.group(1)), src[a:b])


TRAY_EMPTY = ("type=sheetFeedAutoNonRemovableTray;dimunit=micrometers;mediafeed=279400;mediaxfeed=215900;maxcapacity=100;level=0;unit=percent;status=19;name=Tray\\ 1;,"
              "type=sheetFeedPull;dimunit=micrometers;mediafeed=152400;mediaxfeed=101600;maxcapacity=-2;level=-2;unit=percent;status=19;name=Tray\\ 2;")


def answer(levels=LEVELS, age_days=32, reasons="marker-supply-low-warning,media-empty-report", extra="", names=NAMES, tray=""):
    extra += "        printer-input-tray (1setOf octetString) = %s\n" % tray if tray else ""
    return ("        printer-make-and-model (textWithoutLanguage) = HP Test 7200 series\n"
            "        printer-state-reasons (1setOf keyword) = %s\n"
            "        marker-change-time (integer) = %d\n"
            "        marker-names (1setOf nameWithoutLanguage) = %s\n"
            "        marker-colors (1setOf nameWithoutLanguage) = %s\n"
            "        marker-low-levels (1setOf integer) = 10,2\n"
            "        marker-high-levels (1setOf integer) = 100,100\n"
            "        marker-levels (1setOf integer) = %s\n%s"
            % (reasons, int(time.time()) - age_days * 86400, names, COLORS, levels, extra))


# The checks below read the page's own text. A page that is not built this way (an older one) fails here in one line,
# and the live parts 12 and 13 still run against it.
try:
    awk = template(prn_raw, "readonly property string inkAwk:")
    ask = template(prn_raw, "readonly property string liveScript:").replace("${page.inkAwk}", awk)
    kept_script = template(prn_raw, "readonly property string keptScript:").replace("${page.inkAwk}", awk)
    ok(awk.startswith("awk '") and ask.count(awk) == 1 and kept_script.count(awk) == 1 and "ipptool" not in prn.split("id: collector", 1)[1].split("stdout:", 1)[0],
       "one reader for both answers: the printing service's copy and the printer's own; the read of the lists asks no printer")
    NAME_ROW = "printf 'N\\t%s\\n' " + '"$who"'
    ok(ask.lstrip().startswith("who=$1") and kept_script.lstrip().startswith("who=$1") and NAME_ROW in ask and NAME_ROW in kept_script,
       "each question is to the one printer it is given, and its answer starts with that printer's name")


    r = subprocess.run(["sh", "-c", awk], input=answer(), capture_output=True, text=True, timeout=30)
    rows = [l.split("\t") for l in r.stdout.splitlines()]
    ok(r.returncode == 0 and ["M", "tri-color cartridge", "10", "#00FFFF#FF00FF#FFFF00"] in rows and ["M", "black cartridge", "30", "#000000"] in rows,
       "the reader keeps the three colours of the one cartridge together, with its one level (low and high marks are not taken for levels)", (r.returncode, r.stdout, r.stderr))
    ok(any(x[0] == "T" and x[1].isdigit() for x in rows) and ["R", "marker-supply-low-warning,media-empty-report"] in rows and ["K", "model", "HP Test 7200 series"] in rows,
       "it also reads when the levels were told, the printer's state words and who made it", r.stdout)

    work11 = tempfile.mkdtemp(prefix="t0144-ink-")
    try:
        def tool(name, body):
            with open(os.path.join(work11, name), "w", encoding="utf-8") as fh:
                fh.write("#!/bin/sh\necho \"%s $*\" >> \"$T0144_INK\"\n%s\n" % (name, body))
            os.chmod(os.path.join(work11, name), 0o755)

        def ask_it(device, printer="answers", finder=""):
            mark = os.path.join(work11, "calls")
            if os.path.exists(mark):
                os.remove(mark)
            tool("lpstat", "echo 'device for Test: %s'" % device)
            tool("ippfind", finder or "exit 1")
            with open(os.path.join(work11, "answer"), "w", encoding="utf-8") as fh:
                fh.write("        status-code = successful-ok (successful-ok)\n" + answer(age_days=0, extra="        printer-firmware-string-version (textWithoutLanguage) = FW1.2\n"))
            tool("ipptool", "cat \"$T0144_DIR/answer\"" if printer == "answers" else "exit 1")
            if not os.path.exists("/usr/share/cups/ipptool/get-printer-attributes.test"):
                return None, "", []
            r = subprocess.run(["sh", "-c", ask, "sh", "Test"], env={"PATH": work11 + os.pathsep + "/usr/bin:/bin", "T0144_INK": mark, "T0144_DIR": work11, "LANG": "C.UTF-8"},
                               capture_output=True, text=True, timeout=60, stdin=subprocess.DEVNULL)
            return r.returncode, r.stdout, open(mark, encoding="utf-8").read().splitlines() if os.path.exists(mark) else []

        rc, out, calls = ask_it("ipp://192.0.2.7/ipp/print")
        if rc is None:
            print("skip  the printing tools' question file is not on this computer: the page asks nothing here, and so does this part")
        else:
            asked = [c for c in calls if c.startswith("ipptool ")]
            ok(rc == 0 and out.startswith("N\tTest\nW\tanswered\n") and "M\ttri-color cartridge\t10\t#00FFFF#FF00FF#FFFF00" in out and "K\tfirmware\tFW1.2" in out,
               "a printer set up by its address is asked itself, and its answer is read", (rc, out))
            ok(len(asked) == 1 and "-T 3" in asked[0] and "ipp://192.0.2.7/ipp/print" in asked[0] and "get-printer-attributes.test" in asked[0],
               "one question, the read-only one, with a three second limit", asked)
            rc, out, calls = ask_it("ipp://192.0.2.7/ipp/print", printer="silent")
            ok(rc == 0 and out == "N\tTest\nW\tsilent\n", "no answer: the page hears 'silent', and nothing else", (rc, out))
            rc, out, calls = ask_it("dnssd://HP%20Test._ipp._tcp.local/?uuid=11111111-2222-3333-4444-555555555555", finder="echo ipp://found.local:631/ipp/print")
            ok(out.startswith("N\tTest\nW\tanswered\n") and any(c.startswith("ippfind ") and "--txt-uuid 11111111-2222-3333-4444-555555555555" in c for c in calls)
               and any(c.startswith("ipptool ") and "ipp://found.local:631/ipp/print" in c for c in calls),
               "a printer set up by its name is found again by its id on the local network, then asked", (out, calls))
            rc, out, calls = ask_it("socket://192.0.2.9:9100", printer="silent")
            ok(out == "N\tTest\nW\tapart\n" and any("ipp://192.0.2.9/ipp/print" in c for c in calls), "a raw-port printer is tried once at the usual place and is never called silent", (out, calls))
            rc, out, calls = ask_it("usb://HP/Test?serial=1")
            ok(out == "N\tTest\nW\tapart\n" and not any(c.startswith("ipptool ") for c in calls), "a printer on a cable is not asked over the network", (out, calls))
    finally:
        shutil.rmtree(work11, ignore_errors=True)

    # the page's own reading of those rows, run by Qt's JS engine where there is one (qjs is not needed: node, else the live part proves it)
    def body(start):
        """What stands between the braces that open after `start` in the page (its braces are balanced)."""
        a = prn_raw.index("{", prn_raw.index(start) + len(start) - 1)
        depth, i = 0, a
        while True:
            depth += {"{": 1, "}": -1}.get(prn_raw[i], 0)
            if depth == 0:
                return prn_raw[a + 1:i]
            i += 1


    def fn(name):
        head = prn_raw[prn_raw.index("function " + name + "("):]
        return "function " + head[head.index("("):head.index("{")] + "{" + body("function " + name + "(") + "}"


    ok(re.search(r"readonly property bool inkOld:\s*!page\.inkLive\s*&&\s*page\.keptInk\.time\s*>\s*0\s*&&\s*page\.readAt\s*/\s*1000\s*-\s*page\.keptInk\.time\s*>\s*86400", prn),
       "a kept level counts as old after one day")
    ok(re.search(r"opacity:\s*page\.inkOld\s*\?\s*0\.5\s*:\s*1", prn) and len(re.findall(r'qsTr\("as of %1"\)\.arg\(page\.inkDate\)', prn)) >= 3,
       "an old level is drawn fainter and says its day: on the stage, to a screen reader and on its card")
    ok(re.search(r"readonly property var supplies:\s*page\.markers\.filter\(function \(m\) \{ return m\.level >= 0; \}\)", prn)
       and 'qsTr("the printer does not say")' in prn and 'qsTr("The printer does not say how much is left")' in prn,
       "-1, -2 and -3 are 'the printer does not say': no bar on the stage, plain words on the card")
    ok(len(re.findall(r"page\.readSubject\(\)", prn)) == 2 and "page.readSubject()" in prn.split("id: collector", 1)[1].split("stderr:", 1)[0]
       and re.search(r"onSubjectChanged:\s*\{[^}]*if \(!page\.gathering\)\s*page\.readSubject\(\)", prn) and "onFocusPrinterChanged" not in prn
       and "Timer" not in scrub(prn.split("function readSubject", 1)[1].split("function faultWords", 1)[0]),
       "the picked printer is asked in two cases only: once after each read of the printing service, and at once when another is picked; no clock")
    ok(not re.findall(r"page\.(?:markers|keptInk|liveInk|asked|inkLive|readAt)\s*=[^=]", prn) and len(re.findall(r"page\.reading\s*=[^=]", prn)) == 4
       and re.search(r"readonly property var shown:\s*page\.reading\.who === page\.subject \? page\.reading : page\.blank\(page\.subject\)", prn)
       and all(re.search(r"property \w+ %s:\s*page\.shown\.%s\b" % (a_, b_), prn) for a_, b_ in (("keptInk", "kept"), ("liveInk", "live"), ("asked", "asked"), ("readAt", "at"))),
       "ink, trays, faults, model and firmware all come from one reading, shown only while it is the picked printer's; the page writes nothing else")
    heard = prn.split("function heard(rd, text)", 1)[1].split("\n    }", 1)[0]
    ok(re.search(r"if \(rd\.serial !== page\.readSerial \|\| rd\.who !== page\.subject \|\| got\.who !== rd\.who\)\s*return;", heard)
       and heard.index("return;") < heard.index("page.reading ="),
       "an answer is taken only when it is to the newest question, for the printer picked now, and names that printer itself")
    ask_now = prn.split("function readSubject()", 1)[1].split("\n    }", 1)[0]
    ok(re.search(r"out\[i\]\.dropped = true;\s*out\[i\]\.running = false;", ask_now) and re.search(r"if \(page\.reading\.who !== who \|\| !can\)\s*page\.reading = page\.blank\(who\);", ask_now)
       and ask_now.index("page.blank(who)") < ask_now.index("createObject"),
       "picking a printer drops every question that is still out and shows nothing of the printer before, then asks")
    ok(re.search(r"readonly property var wrong: page\.lead\(page\.subject\)\s*\n\s*title:[^\n]*wrong \? wrong\.title : page\.subjectPrinter \? page\.subjectLabel", prn)
       and re.search(r": wrong \? page\.subjectLabel \+ \" · \" \+ wrong\.todo", prn)
       and re.search(r"tone:[^\n]*page\.lead\(page\.subject\) \? page\.lead\(page\.subject\)\.level", prn) and "page.defaultLabel :" not in prn
       and re.search(r"model:\s*page\.printReady \? page\.loud\.slice\(1, 4\)\.concat\(page\.notes\.slice\(0, 3\)\)", prn),
       "what is wrong is the stage's first line, with what to do, in the fault's own tone")
    ok(re.search(r"readonly property var wrong:\s*page\.lead\(pr\.modelData\.name\)", prn)
       and re.search(r"var bits = \[pr\.wrong \? pr\.wrong\.title : page\.stateText\(pr\.modelData\)\]", prn) and len(re.findall(r"page\.loud\[0\]", prn)) == 1,
       "the printer's row under Printers says the same thing as the stage: what is wrong with it, not 'Ready'")
    meter = part_src["Meter"]
    ok(re.search(r"property var inks:\s*\[\]", meter) and re.search(r"gradient:\s*meter\.bands > 1 \? bandsLight : null", meter) and "Gradient.Horizontal" in meter,
       "the kit's meter draws one bar in several lights side by side")
    node = shutil.which("node")
    if not node:
        print("skip  node is not here: the page's reading is proven by the live part")
    else:
        js = ("var qsTr = function (t) { return t; };\nvar Qt = { formatDate: function (d) { return d.toISOString().slice(0, 10); } };\n"
              "var page = { asked: '', keptInk: null, liveInk: null, markers: [], inkLive: false, readAt: Date.now(), gathered: true, cupsUp: true, subject: 'Test' };\n"
              + "".join("page.%s = %s;\n" % (n, fn(n)) for n in ("inkRead", "faultWords"))
              + "var liveOf = function () { " + body("property bool inkLive: {") + " };\n"
              + "var faultsOf = function () { " + body("readonly property var faults: {") + " };\n"
              + "function derive() { page.inkLive = liveOf(); page.markers = page.inkLive ? page.liveInk.list : page.keptInk.list; page.inkOld = !page.inkLive && page.keptInk.time > 0 && page.readAt / 1000 - page.keptInk.time > 86400;\n"
              "  page.trays = page.asked === 'answered' ? (page.liveInk.trays || []) : page.inkOld ? [] : (page.keptInk.trays || []);\n"
              "  page.trayEmpty = page.trays.some(function (l) { return l === 0; }) && !page.trays.some(function (l) { return l > 0 || l === -3; });\n"
              "  var s = page.markers.filter(function (m) { return m.level >= 0; });\n"
              "  page.lowestInk = s.reduce(function (t, m) { return t < 0 ? m.level : Math.min(t, m.level); }, -1); page.faults = faultsOf(); }\n"
              "var rows = function (o) { return o.rows; }; var fs = require('fs'); var inp = JSON.parse(fs.readFileSync(0, 'utf8')); var out = [];\n"
              "inp.forEach(function (c) { page.keptInk = page.inkRead(c.kept); page.liveInk = page.inkRead(c.live); page.asked = c.asked;\n"
              "  page.subjectPrinter = { name: 'Test', state: c.state || 'idle', accepting: c.accepting !== false }; derive();\n"
              "  out.push({ live: page.inkLive, old: page.inkOld, markers: page.markers, lowest: page.lowestInk, faults: page.faults, trays: page.trays, trayEmpty: page.trayEmpty }); });\n"
              "console.log(JSON.stringify(out));\n")

        def rows_of(text):
            return subprocess.run(["sh", "-c", awk], input=text, capture_output=True, text=True, timeout=30).stdout

        cases = [{"kept": rows_of(answer()), "live": "", "asked": "silent"},
                 {"kept": rows_of(answer()), "live": "W\tanswered\n" + rows_of(answer(age_days=0)), "asked": "answered"},
                 {"kept": rows_of(answer()), "live": "W\tanswered\n" + rows_of(answer(levels="-2,-2", reasons="none")), "asked": "answered"},
                 {"kept": "", "live": "W\tanswered\n" + rows_of(answer(levels="-2,-3", reasons="media-jam-error,cover-open")), "asked": "answered"},
                 {"kept": rows_of(answer(age_days=0, reasons="none", levels="55,60")), "live": "", "asked": "apart"},
                 # the head's two real printers, read at 12:08 PM on Dec 23 from the printers themselves
                 {"kept": rows_of(answer()), "live": "W\tanswered\n" + rows_of(answer(age_days=0, reasons="media-empty-report,marker-supply-low-warning", tray=TRAY_EMPTY)), "asked": "answered"},
                 {"kept": "", "live": "W\tanswered\n" + rows_of(answer(levels="-2,-2,-2,-2", names="black,cyan,magenta,yellow", reasons="none",
                                                                      tray="type=sheetFeedAutoRemovableTray;maxcapacity=-2;level=-2;status=0;name=Tray\\ 1;")), "asked": "answered"},
                 {"kept": "", "live": "W\tanswered\n" + rows_of(answer(age_days=0, levels="80,90", tray="type=x;maxcapacity=250;level=100;name=T;",
                                                                      reasons="spool-area-full-warning,wifi-not-configured-report,cups-waiting-for-job-completed,moving-to-paused,marker-waste-full-error,media-low-report")), "asked": "answered"},
                 {"kept": rows_of(answer(reasons="paused,media-empty-error", tray=TRAY_EMPTY)), "live": "", "asked": "silent"},
                 # the checker's cases: the service's own words stay when the printer itself answers
                 {"kept": rows_of(answer(age_days=0, reasons="paused", levels="55,60")), "live": "W\tanswered\n" + rows_of(answer(age_days=0, reasons="none", levels="55,60")), "asked": "answered", "state": "paused"},
                 {"kept": rows_of(answer(age_days=0, reasons="paused,offline-report,connecting-to-device", levels="55,60")), "live": "W\tanswered\n" + rows_of(answer(age_days=0, reasons="none", levels="55,60")),
                  "asked": "answered", "state": "paused"},
                 {"kept": rows_of(answer(age_days=0, reasons="none", levels="55,60")), "live": "", "asked": "apart", "accepting": False},
                 {"kept": rows_of(answer(age_days=0, reasons="media-empty-error,marker-supply-low-warning")), "live": "", "asked": "apart"},
                 {"kept": rows_of(answer(age_days=0, reasons="media-empty-error,cover-open-error", levels="55,60")), "live": "W\tanswered\n" + rows_of(answer(age_days=0, reasons="marker-supply-low-warning", levels="55,60")),
                  "asked": "answered"}]
        r = subprocess.run([node, "-e", js], input=json.dumps(cases), capture_output=True, text=True, timeout=60)
        got = json.loads(r.stdout) if r.returncode == 0 and r.stdout.strip() else []
        ok(len(got) == len(cases), "the page's own reading runs on the cases", (r.returncode, r.stderr[-800:]))
        if len(got) == len(cases):
            a, b, c, d, e, envy, officejet, odd, kept_old, paused, stopped, refusing, cable, fresher = got
            kinds = lambda g: [(f["kind"], f["level"]) for f in g["faults"]]
            ok(a["old"] and not a["live"] and [m["level"] for m in a["markers"]] == [10, 30] and kinds(a) == [("offline", "warn")],
               "printer silent, levels 32 days old: they are shown as old, and the one thing said to be wrong is that the printer does not answer", a)
            ok(a["markers"][0]["colours"] == ["#00FFFF", "#FF00FF", "#FFFF00"] and a["markers"][0]["colour"] == "" and a["markers"][1]["colours"] == ["#000000"],
               "the three-colour cartridge keeps its three colours, the black one its one", a["markers"])
            ok(b["live"] and not b["old"] and b["lowest"] == 10 and sorted(kinds(b)) == [("ink", "warn"), ("paper", "warn")],
               "printer answers: its levels are of now, and low ink and no paper are said in plain words", b)
            ok(not c["live"] and c["old"] and [m["level"] for m in c["markers"]] == [10, 30],
               "printer answers 'I do not say' (-2): the kept levels stay, as old ones, never as new", c)
            ok(d["live"] and d["lowest"] == -1 and [m["level"] for m in d["markers"]] == [-2, -3] and kinds(d)[:2] == [("jam", "bad"), ("cover", "bad")],
               "nothing kept and the printer does not say: no level is made up; a jam and an open cover come first, as errors", d)
            ok(not e["old"] and not e["live"] and e["faults"] == [] and e["lowest"] == 55, "a level told today with nothing wrong: no age, no fault", e)
            ok(kinds(envy) == [("paper", "warn"), ("ink", "warn")] and envy["trays"] == [0, -2] and envy["trayEmpty"] and envy["lowest"] == 10 and envy["live"],
               "the real ENVY 7200 (media-empty-report, marker-supply-low-warning, tray level 0, inks 10 and 30): out of paper first, then low ink, both warm", envy)
            ok(officejet["faults"] == [] and officejet["trays"] == [-2] and not officejet["trayEmpty"] and officejet["lowest"] == -1 and [m["level"] for m in officejet["markers"]] == [-2] * 4,
               "the real OfficeJet 6960 (none, tray -2, four inks at -2): nothing is said to be wrong and no level is made up", officejet)
            ok(kinds(odd) == [("waste", "bad"), ("spool-area-full", "warn"), ("paused", "warn"), ("wifi-not-configured", "note"), ("paperlow", "note")]
               and [f["title"] for f in odd["faults"]][1] == "Spool area full" and odd["trays"] == [40],
               "loudness follows the suffix (error, warning, report); a word the page has no sentence for is shown as the printer's own words; the service's own working notes are left out", odd)
            ok(kinds(kept_old) == [("paused", "warn"), ("offline", "warn")] and kept_old["trays"] == [],
               "silent printer, old copy: 'paused' (the service knows it now) is said, its 32 day old 'out of paper' and tray count are not", kept_old)
            ok(kinds(paused) == [("paused", "warn")],
               "queue paused in the service, the printer itself answers 'none': paused is still said (the two are joined, the answer does not replace it)", paused)
            ok(kinds(stopped) == [("paused", "warn"), ("unreached", "warn")] and [f["title"] for f in stopped["faults"]][1] == "The printing service cannot reach it",
               "the service says paused and cannot reach the printer, the printer answers this page: both are said, and not as 'the printer does not answer'", stopped)
            ok(kinds(refusing) == [("refusing", "warn")], "a queue that takes no jobs is said on the stage too, not only in its row", refusing)
            ok(kinds(cable) == [("paper", "bad"), ("ink", "warn")] and cable["lowest"] == 10,
               "a printer that cannot be asked (on a cable): the service's copy of today counts, the worse one leads", cable)
            ok(kinds(fresher) == [("ink", "warn")],
               "the printer's own answer is newer than the service's copy of its paper and covers: that copy gives way to it", fresher)
except (ValueError, IndexError, KeyError) as e:
    ok(False, "the Printers page has the parts this section reads (one reading for the picked printer, its two questions, one lead)", repr(e))

# ── 12 and 13: live, with stand-in printers ──────────────────────────────────────────────────────
# A small world of printers that the stand-in lpstat and ipptool answer from (no real tool is run). Each printer has
# the printing service's copy and, where it is on the network, its own answer; Study's own answer comes late.
FRESH = dict(age_days=0)
WORLD = {
    # name: (description, line of `lpstat -p`, device, the service's copy, its own answer or None, seconds its own answer takes)
    "Study": ("Study Printer", "printer Study is idle.  enabled since Tue", "ipp://192.0.2.1/ipp/print",
              answer(levels="55,60", reasons="none", **FRESH),
              answer(levels="10,30", reasons="media-empty-report,marker-supply-low-warning", tray=TRAY_EMPTY.split(",type=")[0],
                     extra="        printer-firmware-string-version (textWithoutLanguage) = ENVY-FW\n", **FRESH).replace("HP Test 7200 series", "HP ENVY 7200"), 2.5),
    "Office": ("Office Printer", "printer Office is idle.  enabled since Tue", "ipp://192.0.2.2/ipp/print",
               answer(levels="80,90", reasons="none", names="black,cyan", **FRESH).replace(COLORS, "#000000,#00FFFF"),
               answer(levels="80,90", reasons="none", names="black,cyan", extra="        printer-firmware-string-version (textWithoutLanguage) = OJ-FW\n", **FRESH)
               .replace(COLORS, "#000000,#00FFFF").replace("HP Test 7200 series", "HP OfficeJet 6960"), 0),
    "Jet": ("Jet Printer", "printer Jet is idle.  enabled since Tue", "ipp://192.0.2.3/ipp/print",
            answer(levels="-2,-2,-2,-2", reasons="none", names="black,cyan,magenta,yellow", **FRESH).replace(COLORS, "#000000,#00FFFF,#FF00FF,#FFFF00"),
            answer(levels="-2,-2,-2,-2", reasons="none", names="black,cyan,magenta,yellow", tray="type=sheetFeedAutoRemovableTray;maxcapacity=-2;level=-2;status=0;name=Tray\\ 1;", **FRESH)
            .replace(COLORS, "#000000,#00FFFF,#FF00FF,#FFFF00"), 0),
    "Den": ("Den Printer", "printer Den disabled since Tue -\n\tPaused", "ipp://192.0.2.4/ipp/print",
            answer(levels="55,60", reasons="paused,offline-report,connecting-to-device", **FRESH), answer(levels="55,60", reasons="none", **FRESH), 0),
    "CableA": ("Cable A", "printer CableA is idle.  enabled since Tue", "usb://HP/A",
               answer(levels="10,30", reasons="media-empty-error,marker-supply-low-warning", tray=TRAY_EMPTY.split(",type=")[0], **FRESH), None, 0),
    "CableB": ("Cable B", "printer CableB is idle.  enabled since Tue", "usb://HP/B",
               answer(levels="80,90", reasons="none", names="black,cyan", **FRESH).replace(COLORS, "#000000,#00FFFF"), None, 0),
}
MOCK_LPSTAT = r'''echo "$(date +%s%3N) lpstat $*" >> "$T0144_LOG"
D=$T0144_MOCK
case "$1" in
  -r) echo "scheduler is running" ;;
  -d) echo "system default destination: Study" ;;
  -p) cat "$D/lpstat-p" ;;
  -o) [ -f "$D/lpstat-o" ] && cat "$D/lpstat-o" ;;
  -l) [ -f "$D/info/$3" ] && cat "$D/info/$3" ;;
  -a) echo "$2 accepting requests since Tue" ;;
  -v) if [ -n "$2" ]; then grep -F "device for $2:" "$D/devices"; else cat "$D/devices"; fi ;;
esac
exit 0'''
MOCK_IPPTOOL = r'''u=
for a in "$@"; do case "$a" in ipp://*|ipps://*) u=$a ;; esac; done
echo "$(date +%s%3N) ipptool $u" >> "$T0144_LOG"
k=$(printf '%s' "$u" | sed 's#[^A-Za-z0-9.]#_#g')
[ -f "$T0144_MOCK/ipp/$k.delay" ] && sleep "$(cat "$T0144_MOCK/ipp/$k.delay")"
[ -f "$T0144_MOCK/ipp/$k" ] || exit 1
printf '        status-code = successful-ok (successful-ok)\n'; cat "$T0144_MOCK/ipp/$k"'''

PROBE_COMMON = r"""
        function find(it, f, d, o) { o = o || []; d = d || 0; if (!it || d > 60) return o; if (f(it)) o.push(it); var k = it.children; for (var j = 0; k && j < k.length; j++) w.find(k[j], f, d + 1, o); return o; }
        function seen(it) { var p = it; while (p) { if (p.visible === false) return false; p = p.parent; } return true; }
        function stage() { return w.find(ld.item, function (q) { return q.isSetStage === true && w.seen(q); })[0] || null; }
        function texts(it) { return w.find(it, function (q) { return q.text !== undefined && q.font !== undefined && typeof q.text === "string" && q.text !== "" && w.seen(q); }).map(function (q) { return q.text; }); }
"""
# 12: one page, a list of steps; each `say` writes the page's state and what the stage and the printers' rows read
PROBE_P = r"""
import Quickshell
import QtQuick
ShellRoot {
    FloatingWindow {
        id: w
        visible: true
        implicitWidth: 1000; implicitHeight: 700
        Loader { id: ld; anchors.fill: parent }
        property var pg: ld.item
""" + PROBE_COMMON + r"""
        function say(tag, when) {
            var pg = w.pg, s = w.stage();
            var first = typeof pg.lead === "function" ? pg.lead(pg.subject) : (pg.loud && pg.loud.length > 0 ? pg.loud[0] : null);
            var rows = w.find(pg, function (q) { return q.kicker !== undefined && q.caption !== undefined && q.detail !== undefined && q.reading !== undefined && w.seen(q); })
                        .map(function (q) { return [q.caption, q.detail]; });
            console.log("T0144P " + JSON.stringify({ tag: tag, at: when || Date.now(), subject: pg.subject, asked: pg.asked, live: pg.inkLive, levels: pg.markers.map(function (m) { return m.level; }),
                faults: pg.faults.map(function (f) { return f.level + ":" + f.title; }), lead: first ? first.title : "", tone: s ? s.tone : "", model: pg.printerModel, fw: pg.printerFirmware,
                trays: pg.trays || [], stage: s ? w.texts(s) : [], rows: rows,
                leaves: w.find(pg, function (q) { return q.objectName === "queueLeaves"; }).map(function (q) { return q.count; }), jobs: pg.jobs.map(function (j) { return j.printer; }) }));
        }
        function pick(name, tag) { var when = Date.now(); w.pg.focusPrinter = name; w.say((tag || "picked") + "-" + name, when); }
        property var steps: [
            [1500, function () { w.say("start"); }],
            [10, function () { w.pick("Office"); }],
            [1200, function () { w.say("office-1s"); }],
            [2800, function () { w.say("office-4s"); }],
            [10, function () { w.pick("Jet"); }],
            [1200, function () { w.say("jet"); }],
            [10, function () { w.pick("Den"); }],
            [1500, function () { w.say("den"); }],
            [10, function () { w.pick("CableA"); }],
            [1200, function () { w.say("cable-a"); }],
            [10, function () { w.pick("CableB"); }],
            [1200, function () { w.say("cable-b"); }],
            [10, function () { w.pick("Study"); }],
            [300, function () { w.pick("Office", "then"); }],
            [300, function () { w.pick("Study", "back"); }],
            [3800, function () { w.say("study-back"); }],
            [10, function () { w.pg.gather(); }],
            [700, function () { w.say("again-early"); }],
            [3500, function () { w.say("again-late"); }]
        ]
        property int at: -1
        Timer {
            id: tick
            interval: 400; running: true; repeat: false
            onTriggered: {
                if (w.at < 0) { ld.setSource(Qt.resolvedUrl("SetPagePrinters.qml"), {}); }
                else { try { w.steps[w.at][1](); } catch (e) { console.log("T0144P-ERROR " + e); } }
                w.at++;
                if (w.at >= w.steps.length) { Qt.quit(); return; }
                tick.interval = w.steps[w.at][0]; tick.restart();
            }
        }
    }
}
"""
# 13: every page in a page-sized box (the smallest window: 960x600 leaves the page 712x600), its pills measured
PROBE_G = r"""
import Quickshell
import QtQuick
ShellRoot {
    FloatingWindow {
        id: w
        visible: true
        implicitWidth: 1000; implicitHeight: 700
        Item { id: box; width: 712; height: 600; clip: true
            Loader { id: ld; anchors.fill: parent } }
""" + PROBE_COMMON + r"""
        property var list: [
            ["Access", function (p) { }],
            ["Apps", function (p) { p.probed = true; }],
            ["Bluetooth", function (p) { }],
            ["Browser", function (p) { p.st = { version: "149.0.7801.12", store_now: "basic", https_only: true, theme: true, "default": "chromium.desktop" }; p.probeFailed = false; p.probed = true; }],
            ["Calculator", function (p) { }],
            ["Control", function (p) { }],
            ["Logs", function (p) { }],
            ["Media", function (p) { }],
            ["Monitor", function (p) { }],
            ["Notes", function (p) { var r = []; for (var i = 0; i < 40; i++) r.push({ words: 812, mtime: Date.now() / 1000 - (i % 14) * 86400, modified: Date.now() / 1000 - (i % 14) * 86400 }); p.noteRows = r; p.notesFailed = false; p.notesProbed = true; }],
            ["Online", function (p) { var c = [{ colour: "#ff8800" }, { colour: "#00aa55ff" }]; p.accounts = [{ name: "Home server with a rather long name", id: "a", url: "https://a", user: "u", calendars: c }, { name: "Work", id: "b", url: "https://b", user: "u", calendars: c.concat(c) }]; }],
            ["Printers", function (p) { }]
        ]
        function isPill(q) { return (q.hollow !== undefined && q.links !== undefined && q.value !== undefined && q.label !== undefined && q.tone !== undefined) || w.isFact(q); }
        function isFact(q) { return q.known !== undefined && q.note !== undefined && q.value !== undefined && q.head !== undefined; }      // T-0272: Media's readings stand where its pills were, and keep to the same rules
        function isMark(q) { return q.reach !== undefined && q.glow !== undefined && q.icon !== undefined && q.tint !== undefined; }
        function isButton(q) { return (q.primary !== undefined && q.busyText !== undefined && q.confirmText !== undefined) || (q.activeFocusOnTab === true && !w.isPill(q)); }
        function rect(q) { var p = q.mapToItem(box, 0, 0); return [p.x, p.y, p.x + q.width, p.y + q.height]; }
        function inside(a, b) { var p = a; while (p) { if (p === b) return true; p = p.parent; } return false; }
        function name(q) { return String(q.Accessible.name || q.text || q.name || q).slice(0, 70); }
        function report() {
            var page = w.list[w.i][0], s = w.stage();
            if (!s) { console.log("T0144G " + JSON.stringify({ page: page, stage: false })); return; }
            var S = w.rect(s);
            var pills = w.find(s, function (q) { return w.isPill(q) && w.seen(q) && q.width > 0; });
            var others = w.find(s, function (q) { return (w.isMark(q) || w.isButton(q)) && w.seen(q) && q.width > 0 && q.height > 0; });
            var out = [], laps = [], inner = [], cut = [];
            for (var a = 0; a < pills.length; a++) {
                var q = pills[a], A = w.rect(q);
                if (A[0] < S[0] - 1 || A[2] > S[2] + 1 || A[1] < S[1] - 1 || A[3] > S[3] + 1) out.push([w.name(q), Math.round(Math.max(A[2] - S[2], S[0] - A[0], A[3] - S[3]))]);
                var rest = others.concat(pills.slice(a + 1));
                for (var b = 0; b < rest.length; b++) {
                    if (rest[b] === q || w.inside(q, rest[b]) || w.inside(rest[b], q)) continue;
                    var B = w.rect(rest[b]);
                    var dx = Math.min(A[2], B[2]) - Math.max(A[0], B[0]), dy = Math.min(A[3], B[3]) - Math.max(A[1], B[1]);
                    if (dx > 1 && dy > 1) laps.push([w.name(q), w.name(rest[b]), Math.round(dx), Math.round(dy)]);
                }
                var words = w.find(q, function (t) { return t.text !== undefined && t.font !== undefined && t.text !== "" && w.seen(t); });
                for (var c = 0; c < words.length; c++) {
                    var T = w.rect(words[c]);
                    if (T[0] < A[0] - 0.5 || T[2] > A[2] + 0.5 || words[c].contentWidth > words[c].width + 1) inner.push([w.name(q), Math.round(Math.max(T[2] - A[2], A[0] - T[0], words[c].contentWidth - words[c].width))]);
                    if (words[c].truncated === true) cut.push(w.name(q));
                }
            }
            console.log("T0144G " + JSON.stringify({ page: page, stage: true, scale: Theme.typeScale, width: Math.round(S[2] - S[0]), pills: pills.length, others: others.length,
                names: pills.map(function (q) { return w.name(q); }), out: out, laps: laps, inner: inner, cut: cut }));
        }
        property int i: -1
        property int phase: 0
        Timer {
            interval: 300; running: true; repeat: true
            onTriggered: {
                if (w.phase === 0) {
                    w.i++;
                    if (w.i >= w.list.length) { Qt.quit(); return; }
                    ld.setSource(Qt.resolvedUrl("SetPage" + w.list[w.i][0] + ".qml"), { "colMax": 1120, "gutter": 28 });
                    w.phase = 1;
                } else if (w.phase === 1) { try { w.list[w.i][1](ld.item); } catch (e) { console.log("T0144G-ERROR " + w.list[w.i][0] + " " + e); } w.phase = 2; }
                else if (w.phase < 5) { w.phase++; }
                else { try { w.report(); } catch (e) { console.log("T0144G-ERROR " + w.list[w.i][0] + " " + e); } w.phase = 0; }
            }
        }
    }
}
"""
print("== 12. Printers, live: two and more printers, answers that come late, picking in between")
if not LIVE:
    print("skip  --no-live")
elif not cage or not qs:
    print("skip  cage and qs are needed for the live part (cage: %s, qs: %s)" % (bool(cage), bool(qs)))
elif not os.path.exists("/usr/share/cups/ipptool/get-printer-attributes.test"):
    print("skip  the printing tools' question file is not on this computer: the page asks no printer here, so there is nothing to race")
else:
    base = os.environ.get("TMPDIR") or os.path.expanduser("~/.nyxus/agent-state/scratch")
    work = tempfile.mkdtemp(prefix="t0144-two-", dir=base if os.path.isdir(base) else None)
    run = None
    for d in ("/tmp", tempfile.gettempdir(), "/dev/shm"):
        try:
            run = tempfile.mkdtemp(prefix="t0144y", dir=d)
            break
        except OSError:
            continue
    try:
        os.chmod(run, 0o700)
        tree = os.path.join(work, "tree")
        shutil.copytree(ROOT, tree, ignore=shutil.ignore_patterns(".git", "__pycache__", "*.bak*", "t0144-*"))
        stand = os.path.join(work, "stand-ins")
        os.makedirs(stand)
        bodies = dict(STAND_INS, lpstat=MOCK_LPSTAT, ipptool=MOCK_IPPTOOL, ippfind="exit 1", lpoptions="exit 0", lpinfo="exit 0")
        for tool, text in bodies.items():
            with open(os.path.join(stand, tool), "w", encoding="utf-8") as fh:
                fh.write("#!/bin/sh\n# test stand-in (test_t0144_settings_stages.py): the real tool is never run from this test\n%s\n" % text)
            os.chmod(os.path.join(stand, tool), 0o755)
        path = stand + os.pathsep + os.environ.get("PATH", "/usr/bin")

        def world(name, slow):
            m = os.path.join(work, name)
            os.makedirs(os.path.join(m, "ipp"))
            os.makedirs(os.path.join(m, "info"))
            key = lambda u: re.sub(r"[^A-Za-z0-9.]", "_", u)
            with open(os.path.join(m, "lpstat-p"), "w", encoding="utf-8") as fh:
                fh.write("".join(v[1] + "\n" for v in WORLD.values()))
            with open(os.path.join(m, "lpstat-o"), "w", encoding="utf-8") as fh:      # three jobs wait on Study, none on any other printer
                fh.write("".join("Study-%d newuser %d Tue 23 Dec 2026 10:0%d:00\n" % (n, 1024 * n, n - 10) for n in (11, 12, 13)))
            with open(os.path.join(m, "devices"), "w", encoding="utf-8") as fh:
                fh.write("".join("device for %s: %s\n" % (k, v[2]) for k, v in WORLD.items()))
            for k, v in WORLD.items():
                with open(os.path.join(m, "info", k), "w", encoding="utf-8") as fh:
                    fh.write("\tDescription: %s\n\tLocation: Here\n" % v[0])
                with open(os.path.join(m, "ipp", key("ipp://localhost/printers/" + k)), "w", encoding="utf-8") as fh:
                    fh.write(v[3])
                if v[4] is not None:
                    with open(os.path.join(m, "ipp", key(v[2])), "w", encoding="utf-8") as fh:
                        fh.write(v[4])
                    if slow and v[5]:
                        with open(os.path.join(m, "ipp", key(v[2]) + ".delay"), "w", encoding="utf-8") as fh:
                            fh.write(str(v[5]))
            return m

        def translator():
            """The shell's translation plugin, built from this tree (the installed one is used when it cannot be built)."""
            src = os.path.join(ROOT, "i18n", "loader")
            moc = next((m for m in ("/usr/lib/qt6/moc", shutil.which("moc") or "") if m and os.path.exists(m)), "")
            gxx, pkg = shutil.which("g++"), shutil.which("pkg-config")
            if not (os.path.exists(os.path.join(src, "nyxustranslator.cpp")) and moc and gxx and pkg):
                return ""
            b = os.path.join(work, "plugin")
            shutil.copytree(src, b)
            os.makedirs(os.path.join(b, "plugins", "generic"))
            flag = lambda *a: subprocess.run([pkg] + list(a) + ["Qt6Gui", "Qt6Core"], capture_output=True, text=True).stdout.split()
            r1 = subprocess.run([moc] + flag("--cflags-only-I") + ["nyxustranslator.cpp", "-o", "nyxustranslator.moc"], cwd=b, capture_output=True, text=True)
            r2 = subprocess.run([gxx, "-std=c++17", "-shared", "-fPIC", "-O2", "-I."] + flag("--cflags") + ["nyxustranslator.cpp", "-o", "plugins/generic/libnyxustranslator.so"] + flag("--libs"),
                                cwd=b, capture_output=True, text=True) if r1.returncode == 0 else r1
            return os.path.join(b, "plugins") if r2.returncode == 0 else ""

        plugins = None

        def session(tag, probe, mock, settings, lang="", limit=90):
            home = os.path.join(work, "home-" + tag)
            os.makedirs(os.path.join(home, ".config", "nyxus"))
            with open(os.path.join(home, ".config", "nyxus", "settings.json"), "w", encoding="utf-8") as fh:
                fh.write(json.dumps(dict({"schema_version": 5, "look_set": "ice"}, **settings)))
            with open(os.path.join(tree, "t0144-probe-%s.qml" % tag), "w", encoding="utf-8") as fh:
                fh.write(probe)
            calls = os.path.join(work, "calls-%s.txt" % tag)
            env = {"LANG": "C.UTF-8", "QML_XHR_ALLOW_FILE_READ": "1", "PATH": path, "T0144_CALLS": os.path.join(work, "started-%s.txt" % tag), "T0144_LOG": calls, "T0144_MOCK": mock,
                   "HOME": home, "XDG_RUNTIME_DIR": run, "PYTHONDONTWRITEBYTECODE": "1", "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/t0144-system-bus",
                   "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent/t0144-session-bus", "WLR_BACKENDS": "headless", "WLR_LIBINPUT_NO_DEVICES": "1", "WLR_RENDERER": "pixman",
                   "NYXUS_LOOK": "ice", "QT_QPA_PLATFORM": "wayland"}
            if lang:
                global plugins
                if plugins is None:
                    plugins = translator()
                env.update({"NYXUS_LANG": lang, "NYXUS_SHELL_I18N_DIR": os.path.join(tree, "i18n"), "QT_QPA_GENERIC_PLUGINS": "nyxustranslator"})
                if plugins:
                    env["QT_PLUGIN_PATH"] = plugins
            r = subprocess.run(["timeout", "-k", "5", str(limit), cage, "--", qs, "-p", os.path.join(tree, "t0144-probe-%s.qml" % tag)],
                               env=env, capture_output=True, text=True, stdin=subprocess.DEVNULL)
            log = re.sub(r"\x1b\[[0-9;]*m", "", r.stdout + r.stderr)
            asked = [l.split(" ", 2) for l in open(calls, encoding="utf-8").read().splitlines()] if os.path.exists(calls) else []
            return log, [(int(a[0]), a[1], a[2] if len(a) > 2 else "") for a in asked if a and a[0].isdigit()], r.returncode

        log, asked, rc = session("two", PROBE_P, world("slow", True), {})
        said = {}
        for found in re.findall(r"T0144P (\{.*\})", log):
            row = json.loads(found)
            said[row["tag"]] = row
        if os.environ.get("T0144_KEEP"):
            with open(os.path.join(os.environ["T0144_KEEP"], "two.json"), "w", encoding="utf-8") as fh:
                json.dump({"said": said, "asked": asked}, fh, indent=1)
        tags = ["start", "picked-Office", "office-1s", "office-4s", "picked-Jet", "jet", "picked-Den", "den", "picked-CableA", "cable-a", "picked-CableB", "cable-b", "picked-Study", "then-Office",
                "back-Study", "study-back",
                "again-early", "again-late"]
        ok(all(t in said for t in tags) and "T0144P-ERROR" not in log, "the page ran through all the steps", ([t for t in tags if t not in said], rc, re.findall(r"T0144P-ERROR.*", log)[:3], log[-900:]))
        if all(t in said for t in tags):
            g = lambda t: said[t]
            row = lambda t, who: next((d for c, d in g(t)["rows"] if c == who), "")
            has = lambda t, word: any(word in x for x in g(t)["stage"])       # some line of the stage holds the word
            line = lambda t, word: word in g(t)["stage"]                      # a line of the stage is exactly the word
            ok(g("start")["subject"] == "Study" and g("start")["levels"] == [55, 60] and g("start")["asked"] == "asking" and line("start", "Study Printer"),
               "at first the default printer is the one read: the service's copy is shown while the printer itself is still being asked", g("start"))
            p = g("picked-Office")
            ok(p["subject"] == "Office" and p["levels"] == [] and p["faults"] == [] and p["model"] == "" and not has("picked-Office", "55%") and not line("picked-Office", "Study Printer") and line("picked-Office", "Office Printer"),
               "the moment another printer is picked, nothing of the one before is on the stage: no ink, no fault, no model, no name", p)
            for t in ("office-1s", "office-4s"):
                o = g(t)
                ok(o["subject"] == "Office" and o["asked"] == "answered" and o["levels"] == [80, 90] and o["faults"] == [] and o["model"] == "HP OfficeJet 6960" and o["fw"] == "OJ-FW" and o["trays"] == [],
                   t + ": the picked printer was asked itself, and the stage holds its own answer (the first printer's late answer is dropped)", o)
                ok(line(t, "Office Printer") and not line(t, "Study Printer") and not has(t, "Out of paper") and line(t, "80%") and not line(t, "10%") and not line(t, "55%") and o["tone"] == "ok",
                   t + ": the stage carries the picked printer's name over its own ink, and none of the other printer's words", o["stage"])
                ok(row(t, "Office Printer").startswith("Ready") and row(t, "Study Printer").startswith("Ready"), t + ": no row says another printer's trouble", o["rows"])
            ok(has("office-4s", "Not the default printer · apps use Study Printer"), "a picked printer that is not the default says so, where the default one says apps use it", g("office-4s")["stage"])
            j = g("jet")
            ok(g("picked-Jet")["levels"] == [] and j["levels"] == [-2] * 4 and j["faults"] == [] and has("jet", "the printer does not say") and not any(re.fullmatch(r"\d+%", x) for x in j["stage"]),
               "the checker's two printers: after one with levels, a printer that does not say its levels shows no level at all", j)
            d = g("den")
            ok(d["asked"] == "answered" and d["lead"] == "Printing is paused" and d["faults"] == ["warn:Printing is paused", "warn:The printing service cannot reach it"] and d["tone"] == "warn",
               "queue paused in the service, the printer itself answers 'none': the stage says paused, the service's own words are joined with the printer's", d)
            ok(has("den", "Printing is paused") and "Printing is paused" in row("den", "Den Printer") and not has("den", "The printer apps use unless you pick another"),
               "stage and row say the same thing of the paused printer", (d["stage"], d["rows"]))
            a, b = g("cable-a"), g("cable-b")
            ok(a["asked"] == "apart" and a["levels"] == [10, 30] and a["lead"] == "Out of paper" and a["tone"] == "bad" and "Out of paper" in row("cable-a", "Cable A"),
               "a printer on a cable is not asked itself: the service's copy of today is what the stage and its row say", a)
            ok(g("picked-CableB")["levels"] == [] and b["asked"] == "apart" and b["levels"] == [80, 90] and b["faults"] == [] and b["tone"] == "ok" and not has("cable-b", "Out of paper")
               and row("cable-b", "Cable B").startswith("Ready") and row("cable-b", "Cable A").startswith("Ready") and has("cable-b", "Cable B"),
               "two printers on cables: the good one never says the other's 'Out of paper', without a new search", b)
            k = g("study-back")
            ok(k["subject"] == "Study" and k["asked"] == "answered" and k["levels"] == [10, 30] and k["lead"] == "Out of paper" and k["fw"] == "ENVY-FW" and k["trays"] == [0]
               and "Out of paper" in row("study-back", "Study Printer") and row("study-back", "Office Printer").startswith("Ready"),
               "picking back and forth while answers are out: the printer picked last is the one on the stage, with its own late answer", k)
            ok(g("again-early")["levels"] == [10, 30] and g("again-early")["lead"] == "Out of paper" and g("again-late")["levels"] == [10, 30] and g("again-late")["asked"] == "answered",
               "reading the service again for the same printer keeps its answer on the stage until the new one is in", (g("again-early"), g("again-late")))
            # VER-0398: the stage carries the PICKED printer's name, so its Queue pill and the leaves under the drawn
            # printer count that printer's jobs only. Three jobs wait on Study, none on Office.
            st, of = g("start"), g("office-4s")
            ok(st["jobs"] == ["Study"] * 3 and of["jobs"] == ["Study"] * 3, "the page knows three waiting jobs, all on Study", (st["jobs"], of["jobs"]))
            ok(has("start", "3 · waiting to print") and st.get("leaves") == [3], "Study's stage says three are waiting and draws three leaves", (st["stage"], st.get("leaves")))
            for t in ("picked-Office", "office-1s", "office-4s"):
                ok(line(t, "nothing waiting") and not has(t, "waiting to print") and g(t).get("leaves") == [0],
                   t + ": Office's stage has no queue and no leaves while Study's jobs wait", ([x for x in g(t)["stage"] if "waiting" in x], g(t).get("leaves")))
            ok(has("study-back", "3 · waiting to print") and g("study-back").get("leaves") == [3], "back on Study the three are there again", g("study-back").get("leaves"))

            # what was asked, and when (the stand-ins write each call with its time)
            t0, t1, t2 = g("start")["at"], g("picked-Office")["at"], g("picked-Jet")["at"]
            ipp = [(t, u) for t, tool, u in asked if tool == "ipptool"]
            first = [u for t, u in ipp if t < t1]
            ok(first.count("ipp://localhost/printers/Study") == 1 and first.count("ipp://192.0.2.1/ipp/print") == 1 and len(first) == 2,
               "on opening, one read of the service's copy and one question to the default printer: no more", first)
            office = [u for t, u in ipp if t1 <= t < t2]
            ok(office.count("ipp://localhost/printers/Office") == 1 and office.count("ipp://192.0.2.2/ipp/print") == 1 and len(office) == 2,
               "after picking Office, the service's copy of OFFICE is read and Office is asked: once each, and no other printer", office)
            ok(not [l for l in log.splitlines() if re.search(r"SetPagePrinters\.qml", l) and re.search(r"TypeError|ReferenceError|Binding loop|is not defined|Unable to assign|Cannot assign", l)],
               "the page writes no script error through all of it", [l for l in log.splitlines() if "SetPagePrinters.qml" in l][:4])

        print("== 13. the pills on all twelve pages: none under a mark or a button, none out of its stage, at the smallest window size")
        quick = world("quick", False)
        english = {}
        for tag, lang, scale in (("en", "", 1.0), ("fr", "fr", 1.0), ("es", "es", 1.0), ("big", "", 1.3)):
            settings = {"font_scale": scale, "reduced_motion": True} if scale != 1.0 else {}
            log, asked, rc = session("pills-" + tag, PROBE_G, quick, settings, lang)
            got = {}
            for found in re.findall(r"T0144G (\{.*\})", log):
                row = json.loads(found)
                got[row["page"]] = row
            what = {"en": "English", "fr": "French", "es": "Spanish", "big": "English at text size 130 %"}[tag]
            names = re.findall(r'\["(\w+)", function', PROBE_G)
            ok(len(names) == 12 and all(n_ in got and got[n_].get("stage") for n_ in names) and "T0144G-ERROR" not in log, what + ": all twelve stages were measured",
               ([n_ for n_ in names if n_ not in got], re.findall(r"T0144G-ERROR.*", log)[:3], rc, log[-600:]))
            rows = [got[n_] for n_ in names if n_ in got and got[n_].get("stage")]
            if os.environ.get("T0144_KEEP"):
                with open(os.path.join(os.environ["T0144_KEEP"], "pills-%s.json" % tag), "w", encoding="utf-8") as fh:
                    json.dump(rows, fh, indent=1, ensure_ascii=False)
            if tag == "en":
                english = {r_["page"]: r_["names"] for r_ in rows}
            elif tag in ("fr", "es") and rows and all(r_["names"] == english.get(r_["page"]) for r_ in rows):
                print("skip  %s: the shell's translator plugin is not on this computer and could not be built, the pages came up in English" % what)
                continue
            if tag == "big":
                ok(rows and all(abs(r_["scale"] - 1.3) < 0.01 for r_ in rows), what + ": the session really has the larger text", sorted(set(r_["scale"] for r_ in rows)))
            ok(rows and [r_["page"] for r_ in rows if r_["pills"] == 0] in ([], ["Bluetooth"]) and sum(r_["pills"] for r_ in rows) >= 30,
               what + ": every stage has pills to measure (Bluetooth has none on a computer without a radio)", {r_["page"]: r_["pills"] for r_ in rows})
            ok(not any(r_["laps"] for r_ in rows), what + ": no pill lies under a mark, a button or another pill", {r_["page"]: r_["laps"] for r_ in rows if r_["laps"]})
            ok(not any(r_["out"] for r_ in rows), what + ": no pill runs out of its stage", {r_["page"]: r_["out"] for r_ in rows if r_["out"]})
            ok(not any(r_["inner"] for r_ in rows), what + ": no pill's words run out of the pill", {r_["page"]: r_["inner"] for r_ in rows if r_["inner"]})
            if tag == "en":
                ok(not any(r_["cut"] for r_ in rows), "English at the smallest window: every pill has its whole text (no ellipsis is needed)", {r_["page"]: r_["cut"] for r_ in rows if r_["cut"]})
    finally:
        shutil.rmtree(work, ignore_errors=True)
        if run:
            shutil.rmtree(run, ignore_errors=True)

print("\n%s: %d failure(s)" % (os.path.basename(__file__), fails))
sys.exit(1 if fails else 0)
