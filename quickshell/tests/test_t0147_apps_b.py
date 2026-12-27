#!/usr/bin/env python3
"""test_t0147_apps_b.py [TREE]: the centre-pieces of Files, Media, the Text Editor, Help and Condition (T-0147).

  1. the kit is one file (files/OwnKit.qml) with the parts the five apps share, and it keeps its promises: a thing's
     colour is READ from its picture (never a table of colours), a picture is never fetched from a network, a picture
     is read once (OwnKitSeen.js), no clock runs, and the kit names no colour of its own
  2. Qt's own qmllint finds no error in any file the pass touched
  3. Files: the pane opens on a stage that shows the folder, what it holds by kind and the drive it is on; the drive's
     free space and link speed are read live (read-only, with a time limit, on a change of the drives and not on a
     clock); a drive that is nearly full, read-only or on a slow port says so first; a drive that is not on USB says
     why it has no speed; the side column wears the places' and drives' own marks
  4. Condition: a backup that last ran days ago is not "fine" (the audit, Condition.qml:213) and a waiting firmware
     update is told (read-only, with a time limit, and "not installed" said when fwupd is missing); the Overview's
     stage says what is wrong first and opens it; planted faults are caught
  5. Help: Home opens on the apps this book covers, each a named button in its own mark, and an app's page wears it
  6. Text Editor: the start page is a desk of the recent files, each a named button in its kind's mark; a file that
     is gone says so; New and Open stay
  7. Media: a cover's colour is read from the cover that is already on show; Home's now-card is the stage and wears
     it, the transport bar and an album's page wear the same; a library with nothing in it says so and offers the fix
  8. every new sentence of the pass is in the catalogue, in Spanish and in French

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


TOUCHED = ["files/OwnKit.qml", "Files.qml", "files/FiStage.qml", "files/FiPane.qml", "files/FiRail.qml", "files/FiSideEntry.qml",
           "Condition.qml", "ConditionRing.qml", "Help.qml", "Editor.qml",
           "MediaArt.qml", "MediaHome.qml", "MediaDeck.qml", "MediaDetail.qml", "MediaGrid.qml"]

# ══ 1. the kit ═══════════════════════════════════════════════════════════════════════════════════════════════════
kit = read("files/OwnKit.qml")
kc = code(kit)
for name in ("Own", "Light", "Mark", "Share", "Hairline", "Plate"):
    ok(re.search(r"\bcomponent %s\s*:" % name, kc) is not None, "the kit has %s" % name)
own = part(kc, "component Own:")
ok("getImageData" in own and "drawImage" in own, "Own reads the colour from the picture's own dots")
ok(re.search(r"#[0-9A-Fa-f]{6}\b", kc) is None and "Qt.rgba(" not in kc, "the kit names no colour of its own", re.findall(r"#[0-9A-Fa-f]{6}\b", kc)[:3])
ok("http" not in own and re.search(r'indexOf\("file:"\) === 0', own) is not None, "Own takes a file or an icon-set address only: nothing is fetched from a network")
ok("Seen.has(" in own and "Seen.put(" in own, "a picture is read once and remembered")
ok("property Image picture" in own and re.search(r"drawImage\(pic === null \? src : pic", own) is not None, "a picture already on show is read from there")
ok(re.search(r"\bTimer\b|loops:\s*Animation\.Infinite|running:\s*true", kc) is None, "nothing in the kit runs by itself")
ok("pragma ComponentBehavior: Bound" not in kit, "the kit's parts can be used from the five apps' files (not bound to this one)")
ok(read("files/OwnKitSeen.js").lstrip().startswith(".pragma library"), "the memory of read pictures is one table for the whole shell")
ok("Theme.mxGlowA > 0" in part(kc, "component Light:"), "under Reduce transparency a thing's light is not drawn")
mark = part(kc, "component Mark:")
ok("LookIcons.own(mark.icon)" in mark and "SetGlyph" in mark, "a mark is the icon set's own picture; a thing the set does not draw gets a line mark and no colour")
ok(re.search(r"SetAppIcon \{[^}]*\bmark\.", mark) is None and "sourceComponent: SetAppIcon { size: markApp.px;" in mark,
   "an app the set does not draw gets its own icon: the values reach it under names it does not shadow (SetAppIcon has a `mark` of its own)")
share = part(kc, "component Share:")
ok("Own {" in share and re.search(r"\bTimer\b|Animation", share) is None, "a share line's parts each read their thing's colour, and nothing in it moves")
others = sorted(f for f in os.listdir(os.path.join(ROOT, "files")) if f.startswith("OwnKit")) if kit else []
ok(others == ["OwnKit.qml", "OwnKitSeen.js"], "the kit is one file and its memory", others)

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

# ══ 3. Files ═════════════════════════════════════════════════════════════════════════════════════════════════════
fi = code(read("Files.qml"))
st = code(read("files/FiStage.qml"))
ok(re.search(r"sourceComponent:\s*FiStage\s*\{", code(read("files/FiPane.qml"))) is not None, "a pane opens on the stage")
at = fi.find("id: linkProc")
link = fi[at:fi.find("stdout:", at)] if at >= 0 else ""
ok('command: ["timeout", "3", "sh", "-c",' in link and "/sys/class/block" in link, "the link speed is read from the kernel's own files, with a time limit")
ok(bool(link) and re.search(r"\b(sudo|pkexec|udisksctl|mount|dd|tee)\b", link) is None and ">" not in link.replace("2>/dev/null", ""),
   "the reader writes nothing and asks for no password")
ok(re.search(r"onDevicesChanged:\s*if \(!linkProc\.running\) linkProc\.running = true", fi) is not None, "it reads when the drives change")
ok(re.search(r"Timer\s*\{[^}]*linkProc", fi, re.S) is None, "no clock asks for the link speed")
ok("function driveOf(" in fi and "function linkSpeed(" in fi and "function speedText(" in fi, "the window says which drive a folder is on and how fast its link is")
for need, what in (('qsTr("Nearly full: %1% used.")', "a nearly full drive says so"), ('qsTr("Read-only.")', "a read-only drive says so"),
                   ('qsTr("%1 runs at %2 speed.")', "a fast drive on a slow port says so, with the speed it really runs at"),
                   ('qsTr("not on USB: no link speed to read")', "a drive with no USB link says why it has no speed"),
                   ('qsTr("Empty the Trash or move files off it.")', "and what to do about a full one")):
    ok(need in st, "the stage: " + what)
wrong = part(st, "readonly property string driveWrongText")
ok(wrong.find("nearlyFull") >= 0 and wrong.find("nearlyFull") < wrong.find("slowLink") if "slowLink" in wrong else False, "what is wrong is said in order: full, read-only, slow")
ok("OwnKit.Share" in st and "OwnKit.Mark" in st and "st.pane.shown" in st, "what the folder holds is counted from the rows on show and drawn in each kind's own colour")
ok("MbBar" in st and "st.drive" in st, "the drive's space is a bar from its live figures")
ok(re.search(r"\bTimer\s*\{|loops:|NumberAnimation on", st) is None, "the stage has no clock of its own and nothing moves in it")
ok("Accessible.name" in st, "a screen reader is told the stage")
rail = read("files/FiRail.qml")                 # as written: its addresses (recent:///) hold two slashes
ok(rail.count(" art:") >= 8 and "win.driveArt(" in rail, "the side column wears the places' and drives' own marks", rail.count(" art:"))
ok("OwnKit.Mark" in code(read("files/FiSideEntry.qml")), "a side entry draws its mark from the kit")

# ══ 4. Condition ═════════════════════════════════════════════════════════════════════════════════════════════════
co = code(read("Condition.qml"))
ok(re.search(r"readonly property bool backupStale:\s*win\.backupHadRun && win\.backupLastOk && win\.backupAge >= win\.backupStaleDays", co) is not None,
   "a backup is old when its last good run is days back")
bkrow = [l for l in co.splitlines() if "ok: win.bkLoaded" in l]
ok(len(bkrow) == 1 and "!win.backupStale" in bkrow[0], "the Backup light is not on for an old run", bkrow[:1])
planted = bkrow[0].replace(" && !win.backupStale", "") if bkrow else ""
ok(bool(bkrow) and planted != bkrow[0] and "!win.backupStale" not in planted, "the check above catches the fault when it is planted")
ok('qsTr("No backup for %1 days")' in co and 'qsTr("%1 days old")' in co, "the old backup is told in days, on the board and in the list of what needs you")
at = co.find("id: fwProc")
fw = co[at:co.find("stdout:", at)] if at >= 0 else ""
ok("timeout 20 fwupdmgr get-updates --json" in fw, "firmware updates are asked of fwupd, with a time limit")
ok(re.search(r"fwupdmgr (update|install|refresh|upgrade)\b", co) is None and "pkexec" not in fw and "sudo" not in fw, "only asked: nothing is installed or refreshed from here")
uprow = [l for l in co.splitlines() if "ok: win.updLoaded" in l]
ok(len(uprow) == 1 and "win.fwCount === 0" in uprow[0], "the Updates light is not on while firmware waits", uprow[:1])
ok('qsTr("A firmware update is waiting")' in co and 'qsTr("Firmware updates are not checked: fwupd is not installed")' in co
   and 'qsTr("Firmware updates could not be read: %1")' in co, "a waiting update is told, and so are the two ways it cannot be known")
ok(re.search(r"Timer\s*\{[^}]*fwProc", co, re.S) is None, "no new clock asks fwupd")
stage = around(co, "id: stage")
ok("OwnKit.Plate" in stage and "ConditionRing" in stage and "deep: true" in stage, "the Overview opens on one sheet of glass with the ring in its well")
ok('qsTr("First: %1")' in stage and "stage.first" in stage and 'qsTr("and %1 more below")' in stage, "the stage says what is wrong first, and how much more there is")
ok('qsTr("Open %1")' in stage and 'qsTr("Open in Settings")' in stage, "and opens it")
ok("Accessible.name" in stage, "a screen reader is told the stage")
ok(re.search(r"\bTimer\s*\{|loops:", stage) is None, "the stage has no clock of its own")
ok("function appIconOf(" in co and "DesktopEntries.heuristicLookup" in part(co, "function appIconOf("), "a program that stopped wears its app's own mark (its desktop entry)")
ring = code(read("ConditionRing.qml"))
ok("property bool deep: false" in ring, "the ring draws its depth only where asked")

# ══ 5. Help ══════════════════════════════════════════════════════════════════════════════════════════════════════
he = code(read("Help.qml"))
app = part(he, "component ShelfApp:")
ok("Accessible.role: Accessible.Button" in app and 'qsTr("%1: read its page")' in app and "Accessible.onPressAction: win.go(sa.slug)" in app, "an app on the shelf is a named button")
ok("activeFocusOnTab: true" in app and "Qt.Key_Return" in app and "FocusRing" in app, "it answers the keyboard and shows where the keyboard is")
ok("OwnKit.Mark" in app, "it stands in its own mark and light")
shelf = around(he, "id: shelfStage")
ok("OwnKit.Plate" in shelf and "win.shelf" in shelf and 'qsTr("The apps in this book")' in shelf, "Home opens on the apps this book covers, on one sheet of glass")
ok(re.search(r"readonly property var shelf:", he) is not None and "win.topics" in part(he, "readonly property var shelf:"), "the shelf is made from the book's own pages, not from a list of its own")
ok(re.search(r"OwnKit\.Mark \{ visible: win\.pageIcon !== \"\"", he) is not None, "an app's page wears the app's mark by its title")
ok(re.search(r"\bTimer\s*\{|loops:", shelf) is None, "nothing on the shelf moves by itself")

# ══ 6. Text Editor ═══════════════════════════════════════════════════════════════════════════════════════════════
ed = code(read("Editor.qml"))
sheet = part(ed, "component Sheet:")
ok("Accessible.role: Accessible.Button" in sheet and "Accessible.name" in sheet and "activeFocusOnTab: true" in sheet and "FocusRing" in sheet, "a recent file is a named button for the keyboard")
ok("OwnKit.Mark" in sheet and "win.artFor(" in sheet, "it stands in its kind's own mark")
ok('qsTr("No longer there")' in sheet, "a file that is gone says so")
ok("win.recentOpen(" in sheet and "win.recentMenu(" in sheet, "it opens its file, and its menu")
desk = around(ed, "id: desk")
ok("OwnKit.Plate" in desk and "Sheet {" in desk, "the start page is a desk with the recent files on it")
ok('qsTr("New file")' in desk and 'qsTr("Open…")' in desk, "New and Open stay on it")
ok('qsTr("Nothing opened yet. The files you open will lie here, ready to pick up again.")' in desk, "an empty desk says so")
ok("function artFor(" in ed and "LookIcons.entryName" in part(ed, "function artFor("), "a file's mark is the one Files gives the same file")
ok(re.search(r"\bTimer\s*\{|loops:", desk) is None, "nothing on the desk moves by itself")

# ══ 7. Media ═════════════════════════════════════════════════════════════════════════════════════════════════════
art = code(read("MediaArt.qml"))
ok("property bool own: false" in art and 'source: root.own ? root._shown : ""' in art, "a cover reads its colour only where asked")
ok(re.search(r"OwnKit\.Own \{ id: ownEye; source: [^;]+; picture: img \}", art) is not None, "it is read from the cover that is on show, not from the file a second time")
ok(re.search(r"function _note\(\) \{ root\._shown = img\.status === Image\.Ready \? String\(img\.source\) : \"\"; \}", art) is not None,
   "a colour is kept under the name of the cover it was read from, never the one still loading")
ok("readonly property bool tinted: root.ready && ownEye.known" in art, "a sleeve with no cover has no colour")
ok("OwnKit.Light" in art and "root.tinted && root.ownGlow > 0" in art, "its light lies under it, and only when a colour was read")
mh = code(read("MediaHome.qml"))
card = around(mh, "id: nowCard")
ok("OwnKit.Plate" in card and "MediaCover {" in card and "ownGlow" not in card, "Home's now-card is one sheet of glass, and its cover the same sleeve as everywhere in Media")
ok("SwaSlab" not in card.split("Row {")[0], "one glass surface, not a slab in a slab")
ok(re.search(r"readonly property bool bare: home\.a\.loaded && !home\.a\.tracks\.length", card) is not None and 'qsTr("No music found")' in card
   and 'qsTr("Add a music folder…")' in card and "home.a.addLibraryFolder()" in card, "a library with nothing in it says so first and offers the fix")
for need, what in (("home.a.toggle()", "Play / Pause"), ("home.a.next()", "Next"), ('home.a.go("queue")', "Up Next"), ('home.a.go("now")', "the way to Now Playing")):
    ok(need in card, "the card keeps " + what)
# T-0258 (the owner's look for Media): the light of the playing cover lies behind the WHOLE window, once, so no cover in it wears a glow of its own
ground = code(read("MediaGround.qml"))
ok("MediaGround {" in code(read("Media.qml")) and "Image {" in ground, "the light of the playing record lies behind the whole window")
for f in ("MediaDeck.qml", "MediaDetail.qml", "MediaGrid.qml", "MediaWall.qml"):
    t = code(read(f))
    ok("MediaCover {" in t and "ownGlow" not in t, f + ": its covers are sleeves without a light of their own (a wall of covers is not a wall of lights)")

# ══ 8. the words ═════════════════════════════════════════════════════════════════════════════════════════════════
pot = read("i18n/nyxus-shell.pot").replace('msgid ""\n"', 'msgid "').replace('"\n"', "")      # a long sentence is cut over lines there
es = read("i18n/es.tsv")
fr = read("i18n/fr.tsv")
WORDS = ["Nearly full: %1% used.", "Read-only.", "not on USB: no link speed to read", "What is in it",
         "A firmware update is waiting", "No backup for %1 days", "%1 days old", "Firmware waiting", "First: %1", "and %1 more below",
         "Firmware updates are not checked: fwupd is not installed", "The apps in this book", "%1: read its page",
         "No longer there", "Nothing opened yet. The files you open will lie here, ready to pick up again.",
         "No music found", "Add a music folder…", "NOTHING TO PLAY"]
for w in WORDS:
    in_pot = ('msgid "%s"' % w.replace('"', '\\"')) in pot
    tr = [any(l.startswith(w + "\t") and len(l.split("\t")) > 1 and l.split("\t")[1].strip() for l in t.splitlines()) for t in (es, fr)]
    ok(in_pot and all(tr), "in the catalogue, in Spanish and in French: " + w, "pot=%s es=%s fr=%s" % (in_pot, tr[0], tr[1]))

print("\n%s: %d failed" % ("PASS" if not fails else "FAIL", fails))
sys.exit(1 if fails else 0)
