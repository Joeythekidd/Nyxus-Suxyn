#!/usr/bin/env python3
"""T-0218: Files stands in the Control Board's frame.

What was built, and what this test holds:

  1. The stage over the list and the cards under it are one kind of card (files/FiCard.qml): the Board's frame with the
     name in its line, on the pane's columns, and nothing of its own behind it.
  2. The list is a framed table. In a split each half carries its name and count in its line. High contrast: one outline.
  3. The cards under the list (files/FiHere.qml) are there only in room a SHORT list leaves. They are worked out from the
     rows the pane already holds: nothing is read, nothing runs on a clock. Newest, Largest and the ages are run here as
     they are written, on a made-up folder.
  4. The rail's section names, and every open heading of the sheets and the preview, carry the Board's rule.
  5. The drive is told in one place: the foot strip and the status line step back while the stage shows it.
  6. The check box is there when it is off, and it, the apps of "Open with", the kinds and the lower cards are keyboard stops.
  7. Two old faults stay mended: the halves of a split lay on each other (it was read once whether a pane is the right
     half), and a path too long for its bar grew and shrank without end, so the pane was never laid out.
  8. A larger text: the list's columns grow with it, so none lies on the next, and what was measured is measured again.

Run: PYTHONDONTWRITEBYTECODE=1 python3 tests/test_t0218_files.py     (exit 0 = PASS)
"""
import json, pathlib, re, shutil, subprocess, sys

repo = pathlib.Path(__file__).resolve().parent.parent
qs = repo / "quickshell"
bad = 0
def ok(cond, msg):
    global bad
    print(("PASS " if cond else "FAIL ") + msg)
    if not cond: bad += 1
def read(p): return (qs / p).read_text(encoding="utf-8")
def code(text): return re.sub(r"(?m)(^|\s)//[^\n]*", r"\1", text)
def block(text, start):
    """The braces that open after `start`, with what stands in them."""
    at = text.index(start)
    i = text.index("{", at + len(start) - (1 if start.endswith("{") else 0))
    depth, j = 0, i
    while True:
        depth += {"{": 1, "}": -1}.get(text[j], 0)
        j += 1
        if depth == 0: return text[i:j]
def node(js):
    run = subprocess.run([shutil.which("node"), "-e", js], capture_output=True, text=True, timeout=60)
    if run.returncode != 0:
        print(run.stderr)
        return None
    return json.loads(run.stdout)

F = {n: code(read("files/%s.qml" % n)) for n in (
    "FiCard", "FiHair", "FiHere", "FiStage", "FiPane", "FiPanes", "FiBody", "FiRail", "FiCheck", "FiSheet", "FiSheetApps", "FiSheetClash",
    "FiSheetProps", "FiSheetBatch", "FiInfoView", "FiProgress", "FiStatusLine", "FiLocBar", "FiListHeader", "FiColumns", "FiPreviewCol")}
pane, here, stage, card = F["FiPane"], F["FiHere"], F["FiStage"], F["FiCard"]

# ---------------------------------------------------------------- 1. one kind of card
ok(card.count("BoardFrame {") == 1 and "title: fc.title" in card and "note: fc.told" in card and "level: fc.level" in card,
   "a Files card is the Board's frame with its name in the line")
ok(not re.search(r"\b(Rectangle|RoseFace|MatteWell|MbPool|SwaPlate|Gradient|SmoothRect)\s*\{", card), "a Files card lays nothing of its own on the glass")
ok("if (frame.fits(" in card and "return says[i];" in card, "what stands at the line's far end is told whole or in fewer words, never cut")
ok(stage.count("FiCard {") == 3 and "BoardFrame {" not in stage, "the stage is three of these cards")
ok(here.count("FiCard {") == 3 and "BoardFrame {" not in here, "and so are the cards under the list")
need = re.search(r"readonly property int bodyNeed: ([^\n]+)", stage)
ok("implicitHeight: Theme.up4(Theme.lhLabel + Theme.s3 + st.bodyNeed + Theme.s5)" in stage and need is not None
   and not re.search(r"st\.(gone|reading|chosen|hasDrive|driveWrong|tally|pane)\b", need.group(1)), "the stage has one height in every state")

# ---------------------------------------------------------------- 2. the list is a framed table
well = pane[pane.index("id: well\n"):pane.index("id: under")]
frame = block(well, "BoardFrame {")
ok("title: pn.win.split ? pn.placeName : \"\"" in frame and "pn.counted(pn.shown.length)" in frame and "lit: areaDrop.hot || (pn.win.split && pn.isActive)" in frame,
   "in a split each half has its name and count in its line, and the half in use is lit")
ok("anchors.topMargin: Theme.hair + (Theme.mxBleed ? wellFrame.inset : 0)" in well, "the list starts under the frame's name, and where it did in the other looks")
ok("visible: !(Theme.mxBleed && Theme.highContrast)" in well and "visible: !(Theme.highContrast && (goneFace.visible || nothingFace.visible))" in frame,
   "High contrast: the list has one outline")
ok("Theme.mxBleed ? Theme.soften(Theme.wineLine, Theme.boardLineA) : Theme.swaSeam(Theme.aRule)" in F["FiHair"]
   and all("FiHair {" in F[n] for n in ("FiListHeader", "FiColumns", "FiPreviewCol")),
   "the hairlines inside it are the Board's line")

# ---------------------------------------------------------------- 3. under a short list only, from what is already read
under = block(pane[pane.index("Loader {\n            id: under"):], "Loader {")
ok(re.search(r"active: pn\.staged && !pn\.searchMode && pn\.viewMode !== \"columns\" && under\.fits >= 3 && pn\.shown\.length >= 2", under) is not None
   and "sourceComponent: FiHere {" in under, "the cards under the list are made only where three of their rows fit under it")
ok("well.height" not in under and "listView.height" not in under and "pn.height - well.y - under.need" in under,
   "the room is asked of the pane, never of the list's own height, which the cards change")
ok("readonly property bool staged: Theme.mxBleed && !pn.win.split && !pn.win.pickMode && pn.win.height >= 660 && pn.crumbs.length > 0" in pane,
   "no stage and no lower cards in a split, a file dialog, a short window or another look")
runs = re.compile(r"\b(Timer|Process|FileView|Socket|FrameAnimation|NumberAnimation|ColorAnimation|SequentialAnimation|XMLHttpRequest)\b|Quickshell\.Io|\bloops\s*:")
ok(not any(runs.search(F[n]) for n in ("FiCard", "FiHair", "FiHere", "FiStage")), "nothing is read and nothing runs for the stage and the cards")
ok(not any(re.search(r"\"#[0-9a-fA-F]{3,8}\"|Qt\.rgba\(", F[n]) for n in ("FiCard", "FiHair", "FiHere", "FiStage", "FiCheck", "FiProgress", "FiSheetClash")),
   "their colours come from the theme")

if shutil.which("node") is None:
    print("SKIP node is not here: Newest, Largest, the ages and `chooseAll` were not run")
else:
    weigh = re.sub(r"function weight\(e: var\): real", "function weight(e)", here[here.index("function weight("):here.index("readonly property var ages")])
    prop = lambda name: block(here, "readonly property var %s: {" % name)
    got = node("""
        const qsTr = s => s, pad = n => String(n).padStart(2, "0");
        const ago = d => { const t = new Date(); t.setHours(12, 0, 0, 0); t.setDate(t.getDate() - d); return t.getFullYear() + "-" + pad(t.getMonth() + 1) + "-" + pad(t.getDate()) + " 12:00"; };
        const file = (name, size, d) => ({ name, nk: name, path: "/" + name, dir: false, size, mtimeText: d === null ? "" : ago(d) });
        const folder = (name, items, d) => ({ name, nk: name, path: "/" + name, dir: true, items, mtimeText: ago(d) });
        const hr = { rows: 3, files: { visible: true }, pane: { inRecent: false, shown: [] } };
        %s
        hr.weight = weight;
        const newest = () => %s, largest = () => %s, ages = () => %s;
        const out = {};
        hr.pane.shown = [folder("many", 40, 400), file("a", 10, 0), file("b", 900, 8), file("c", 0, null), file("d", 90, 7), file("e", 500, 31), file("f", 1, 366)];
        out.newest = newest().map(e => e.name);
        out.largest = largest().rows.map(e => e.name); out.whole = largest().whole;
        out.ages = ages().map(a => a.paths.join(""));
        hr.pane.inRecent = true; out.recent = newest().length; hr.pane.inRecent = false;
        hr.files.visible = false; out.hidden = ages().length; hr.files.visible = true;
        hr.pane.shown = [folder("x", 3, 1), folder("y", 12, 1), folder("empty", 0, 1), file("only", 5, 1)];
        out.folders = largest().rows.map(e => e.name);
        console.log(JSON.stringify(out));""" % (weigh, *("(function () %s)()" % prop(p) for p in ("newest", "largest", "ages"))))
    ok(got is not None and got["newest"] == ["a", "d", "b"], "Newest: the last to change first; a thing with no date is left out")
    ok(got is not None and got["largest"] == ["b", "e", "d"] and got["whole"] == 1501, "Largest: files by size, each a share of all the files that have one")
    ok(got is not None and got["folders"] == ["y", "x"], "Largest: where there are only folders, those that hold the most; an empty one is left out")
    ok(got is not None and got["ages"] == ["/a", "/d", "/b/e", "/f", "/many"], "the ages: today, up to 7, 31 and 366 days, older")
    ok(got is not None and got["recent"] == 0 and got["hidden"] == 0, "no Newest in Recent (that list is in this order); the ages are counted again when the window comes back")
    got = node("""
        const log = [], win = { focusPane: () => {} };
        const pn = { win: win, sel: {}, selPaths: [], shown: ["/a", "/b", "/c"].map(path => ({ path })), reveal: i => log.push("reveal " + i), desk: { forceActiveFocus: () => log.push("keys") } };
        const chooseAll = function (paths) %s;
        const now = () => Object.keys(pn.sel).join("");
        const set = () => { pn.selPaths = Object.keys(pn.sel); };
        const out = [];
        chooseAll([]); out.push(now()); chooseAll(["/b", "/c"]); set(); out.push(now()); chooseAll(["/c"]); set(); out.push(now()); chooseAll(["/c"]); set(); out.push(now());
        console.log(JSON.stringify([out, log]));""" % block(pane, "function chooseAll(paths) {"))
    ok(got == [["", "/b/c", "/c", ""], ["reveal 1", "keys", "reveal 2", "keys", "keys"]],
       "a kind or an age chooses exactly its things, brings the first into view, gives the folder the keyboard, and lets go when pressed again")

# ---------------------------------------------------------------- 4. the Board's rule after an open name
rail = F["FiRail"]
ok(re.findall(r"\n    Head \{ label: qsTr\(\"(\w+)\"\) \}", rail) == ["Places", "Bookmarks", "Devices", "Network"]
   and "ruled: true" in block(rail, "component Head: Item {") and "AppNav { cap:" not in rail, "the rail's four section names carry the rule")
for n in ("FiSheetProps", "FiSheetBatch", "FiInfoView"):
    caps = [block(F[n][m.start():], "AppCap {") for m in re.finditer(r"AppCap \{", F[n])]
    ok(len(caps) > 0 and all("ruled: true" in c for c in caps), "%s: every heading carries the rule" % n)

ok("title: fiRoot.head; note: fiRoot.which" in F["FiProgress"] and '(win.xferPhase === "verify" ? qsTr("Checking") : win.xferVerb()).replace(/ de$/, "")' in F["FiProgress"],
   "the copy card's name stands alone, whatever is being done and in whatever language")

# ---------------------------------------------------------------- 5. the drive is told once
app = code(read("Files.qml"))
ok(re.search(r"id: capRow\s+visible: foot\.used >= 0 && !foot\.pn\.staged\n", app) is not None,
   "the foot strip's drive steps back while the stage shows the same drive")
ok("pn.freeText.length && !pn.staged" in F["FiStatusLine"], "and so does its room in the status line")
ok("win.say(j.error)" not in pane and "text: pn.loadError" in pane, "why a folder cannot be shown is told in the list's place, for as long as it is so")

# ---------------------------------------------------------------- 6. for the keyboard and a screen reader
check = F["FiCheck"]
ok(all(s in check for s in ("activeFocusOnTab: true", "Keys.onSpacePressed", "Keys.onReturnPressed", "Accessible.role: Accessible.CheckBox", "Accessible.checked: ck.checked", "FocusRing {"))
   and "border.color: ck.checked || ckHov.hovered ? Theme.mbW : Theme.mbT2" in check, "the check box is seen when it is off, and Space or Enter turns it")
apps = F["FiSheetApps"]
ok(all(s in apps for s in ("function press() { fiRoot.win.launchWith(appRow.modelData.id); }", "activeFocusOnTab: true", "Keys.onSpacePressed: appRow.press()", "Keys.onReturnPressed: appRow.press()", "FocusRing {")),
   "Open with: an app is picked with the keyboard too")
ok("sheetFlick.contentY = " in block(F["FiSheet"], "function bringIn(it) {"), "a stop below a long sheet's edge is brought into view")
for n, part, stops in (("FiStage", "kinds", 1), ("FiHere", "here", 2)):
    t = F[n]
    ok(t.count('readonly property string tabPart: "%s"' % part) == stops and t.count("FocusRing {") == stops and len(re.findall(r"function press\(\)", t)) == stops
       and t.count("Accessible.onPressAction:") == stops and len(re.findall(r"Keys\.forwardTo: \[\w+\.pane\.desk\]", t)) == stops,
       "%s: what can be clicked is a stop with a ring, a name and a press" % n)
walk = block(F["FiBody"], "function partKey(")
ok('cards = part === "here"' in walk and "if (!side && !cards)" in walk, "the lower cards are walked with all four arrows")

# ---------------------------------------------------------------- 7. the two old faults
ok(re.search(r"readonly property bool isRight: pn\.win\.layoutRev >= 0 && !!\(pn\.win\.at && pn\.win\.at\.right === pn\)", pane) is not None,
   "a pane asks again whether it is the right half when a half is opened or closed")
bar = F["FiLocBar"]
ok("readonly property int pic: crumbItem.modelData.icon ? 22 : 0" in bar and "crumbIcon.visible" not in bar,
   "a folder's width in the path never hangs on whether its picture is showing")
ok("crumbFlick.gap = Math.max(0, first - crumbFlick.contentX)" in block(bar, "function fit() {") and "x: -crumbFlick.gap" in bar,
   "a path too long for its bar starts at the bar's edge")

# ---------------------------------------------------------------- 8. a larger text (Settings, Accessibility)
rows, grip = code(read("files/FiListView.qml")), code(read("files/FiColGrip.qml"))
ok(all(t.count("Layout.preferredWidth: Theme.typePx(win.colW.%s)" % k) == 1 for t in (F["FiListHeader"], rows) for k in ("size", "kind", "date"))
   and "(gx - grip.startX) / Theme.typeScale)" in grip, "the list's columns grow with the text, heads and rows alike, and a dragged edge stays under the pointer")
ok(all("well.width > Theme.typePx(%d)" % w in pane for w in (640, 700, 470, 360)), "the same columns need a wider list then, so none lies on the next")
for n in ("FiStage", "FiHere", "FiCard"):
    by = re.findall(r"\b(\w+)\.advanceWidth\(", F[n])
    ok(len(by) > 0 and all("%s.height > 0" % m in F[n] for m in by), "%s: words are measured again when the text size changes" % n)
ok(here.count("MbBar {") == here.count("meter: true") == 2 and "width: ageCol.wordW" in here,
   "a share is told by the system's one meter, and the ages stand in the room their longest word needs")

print("test_t0218_files: %s" % ("PASS" if bad == 0 else "%d FAILED" % bad))
sys.exit(1 if bad else 0)
