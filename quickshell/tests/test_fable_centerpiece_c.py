#!/usr/bin/env python3
"""test_fable_centerpiece_c.py [TREE]: the centerpiece pass on Weather, Tasks, Archive, Photos and Settings (T-0109).

Sixteen files: Weather, Tasks, the four Archive parts, the three Photos parts, the Settings window and the page scaffold
every Settings page is built on, and the five most-visited pages (Appearance, About, Sound, Network, Wallpaper).

  1. Qt 6 qmllint reads each of the sixteen files with no error (the linter is first proved on a planted fault)
  2. the design gates, judged on these files alone against the allowance each gate has on record for them
     (corners, one-surface, scale, plaintext; each scanner is first proved on a planted fault), and the contrast
     floor of the theme they all draw with
  3. no personal string in any of them: the repository's own public-tree gate, run on copies of the sixteen
  4. each centerpiece and its small details are there AND wired to real state, and the logic each file had to keep
     (a consent gate, a binding, a hook, the IPC door) is still in it
  5. the pass added no string the catalogue does not already hold for that file

Exit 0 = all pass."""
import concurrent.futures as cf
import importlib.util
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True          # the gate scripts are loaded as modules below: leave no __pycache__ behind

ARGS = [a for a in sys.argv[1:] if not a.startswith("--")]
ROOT = os.path.abspath(ARGS[0] if ARGS else os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
REPO = os.path.dirname(ROOT)
APPS = ["Weather.qml", "Tasks.qml", "Archive.qml", "ArchiveCard.qml", "ArchivePreview.qml", "ArchivePeekStage.qml", "PhotosLibrary.qml", "PhotosGrid.qml", "PhotosCards.qml"]
SHELL = ["Settings.qml", "SetPage.qml"]
PAGES = ["SetPageAppearance.qml", "SetPageAbout.qml", "SetPageSound.qml", "SetPageNetwork.qml", "SetPageWallpaper.qml"]
FILES = APPS + SHELL + PAGES
fails = 0


def ok(cond, what, extra=""):
    global fails
    if not cond:
        fails += 1
    print(("ok    " if cond else "FAIL  ") + what + ("" if cond or not extra else ": " + str(extra)[:700]))
    return bool(cond)


def read(name):
    with open(os.path.join(ROOT, name), encoding="utf-8") as fh:
        return fh.read()


# ── reading QML ──────────────────────────────────────────────────────────────────────────────────
def scrub(src):
    """(code, bare): the source with its comments blanked, and with the inside of every string blanked as well.
    Both keep the length and the lines of the source, so an offset in one is the same place in the other."""
    code, bare = list(src), list(src)
    i, n = 0, len(src)

    def wipe(buf, a, b):
        for k in range(a, b):
            if buf[k] != "\n":
                buf[k] = " "
    while i < n:
        c = src[i]
        if src.startswith("//", i):
            j = src.find("\n", i)
            j = n if j < 0 else j
            wipe(code, i, j)
            wipe(bare, i, j)
            i = j
            continue
        if src.startswith("/*", i):
            j = src.find("*/", i + 2)
            j = n if j < 0 else j + 2
            wipe(code, i, j)
            wipe(bare, i, j)
            i = j
            continue
        if c in "\"'`":
            j = i + 1
            while j < n and src[j] != c:
                if src[j] == "\\":
                    j += 1
                elif src[j] == "\n" and c != "`":
                    break
                j += 1
            wipe(bare, i + 1, min(j, n))
            i = min(j + 1, n)
            continue
        i += 1
    return "".join(code), "".join(bare)


def block_at(bare, pos):
    """The offsets of the innermost { ... } around `pos`, or None."""
    depth, a = 0, pos
    while a >= 0:
        ch = bare[a]
        if ch == "}":
            depth += 1
        elif ch == "{":
            if depth == 0:
                break
            depth -= 1
        a -= 1
    if a < 0:
        return None
    depth, b = 0, a
    while b < len(bare):
        if bare[b] == "{":
            depth += 1
        elif bare[b] == "}":
            depth -= 1
            if depth == 0:
                return a, b + 1
        b += 1
    return None


class Qml:
    def __init__(self, name):
        self.name = name
        self.src = read(name)
        self.code, self.bare = scrub(self.src)

    def obj(self, ident):
        """The body of the object whose own id is `ident` ("" when there is none)."""
        m = re.search(r"\bid:\s*%s\b" % re.escape(ident), self.code)
        if not m:
            return ""
        span = block_at(self.bare, m.start())
        return self.code[span[0]:span[1]] if span else ""

    def after(self, pattern):
        """The body of the block that opens right after `pattern` (a component, a function, a property { })."""
        m = re.search(pattern, self.code)
        if not m:
            return ""
        a = self.bare.find("{", m.end() - 1)
        span = block_at(self.bare, a + 1) if a >= 0 else None
        return self.code[span[0]:span[1]] if span else ""

    def around(self, pattern):
        """The body of the innermost block that holds the end of `pattern`'s first match."""
        m = re.search(pattern, self.code)
        span = block_at(self.bare, m.end() - 1) if m else None
        return self.code[span[0]:span[1]] if span else ""

    def has(self, pattern, where=None):
        return re.search(pattern, self.code if where is None else where, re.S) is not None

    def count(self, pattern, where=None):
        return len(re.findall(pattern, self.code if where is None else where))


def load(path, argv=None):
    """A gate script as a module (its own main() does not run)."""
    spec = importlib.util.spec_from_file_location("gate_" + re.sub(r"\W", "_", os.path.basename(path)), path)
    mod = importlib.util.module_from_spec(spec)
    keep = sys.argv
    sys.argv = [path] + (argv or [])
    try:
        spec.loader.exec_module(mod)
    finally:
        sys.argv = keep
    return mod


# ── 1. qmllint (Qt 6) ────────────────────────────────────────────────────────────────────────────
def find_qmllint():
    for c in filter(None, [os.environ.get("QMLLINT"), "/usr/lib/qt6/bin/qmllint", shutil.which("qmllint6"),
                           "/usr/lib64/qt6/bin/qmllint", shutil.which("qmllint-qt6")]):
        if os.path.exists(c):
            v = subprocess.run([c, "--version"], capture_output=True, text=True)
            if re.search(r"qmllint 6\.", v.stdout + v.stderr):
                return c
    return None


def lint(tool, path):
    r = subprocess.run([tool, "--max-warnings", "-1", "-I", "/usr/lib/qt6/qml", "-I", "/usr/lib64/qt6/qml", "-I", ROOT, path],
                       capture_output=True, text=True)
    out = r.stdout + r.stderr
    errors = [ln for ln in out.splitlines() if re.match(r"\s*Error\b", ln) or "error:" in ln.lower()[:40]]
    return r.returncode, errors, out


def part_lint(tmp):
    tool = find_qmllint()
    if not ok(tool is not None, "qmllint of Qt 6 is on this machine (QMLLINT names another one)"):
        return
    good, bad = os.path.join(tmp, "Good.qml"), os.path.join(tmp, "Bad.qml")
    with open(good, "w", encoding="utf-8") as fh:
        fh.write("import QtQuick\nItem { width: 4 }\n")
    with open(bad, "w", encoding="utf-8") as fh:
        fh.write("import QtQuick\nItem { width: }\n")
    rc, errs, _ = lint(tool, good)
    ok(rc == 0 and not errs, "the linter passes a sound file", errs)
    rc, errs, _ = lint(tool, bad)
    ok(rc != 0 or errs, "the linter catches a planted syntax fault")
    with cf.ThreadPoolExecutor(max_workers=8) as ex:
        for name, (rc, errs, out) in zip(FILES, ex.map(lambda n: lint(tool, os.path.join(ROOT, n)), FILES)):
            ok(rc == 0 and not errs, "qmllint: %s has no error" % name, errs or out[-600:])


# ── 2. the design gates, on these sixteen files ─────────────────────────────────────────────────────
PLANT_SCALE = "import QtQuick\nItem {\n    Column { spacing: 7 }\n    Text { font.pixelSize: 38 }\n" \
              "    Behavior on opacity { NumberAnimation { duration: 333 } }\n}\n"
PLANT_SURFACE = "import QtQuick\nItem {\n    Rectangle { color: \"#D96B3C\" }\n}\n"
PLANT_TEXT = "import QtQuick\nItem {\n    id: it\n    property string title: \"\"\n    Text { textFormat: Text.RichText; text: it.title }\n}\n"


def part_gates(tmp):
    sdir = os.path.join(ROOT, "scripts")
    for gate, stem, plant, cats in (("check-corners.py", "corners", None, None),
                                    ("check-one-surface.py", "one-surface", PLANT_SURFACE, ("warm-hex",)),
                                    ("check-scale.py", "scale", PLANT_SCALE, ("gap", "type", "time"))):
        mod = load(os.path.join(sdir, gate))
        with open(os.path.join(sdir, stem + "-baseline.json"), encoding="utf-8") as fh:
            allowed = json.load(fh)["files"]
        if plant:
            p = os.path.join(tmp, "Plant_%s.qml" % stem.replace("-", "_"))
            with open(p, "w", encoding="utf-8") as fh:
                fh.write(plant)
            got = mod.scan_file(p)
            ok(all(got[c] for c in cats), "%s catches a planted fault (%s)" % (gate, ", ".join(cats)),
               {c: len(got[c]) for c in mod.CATS})
        for name in FILES:
            got = mod.scan_file(os.path.join(ROOT, name))
            over = ["%s %d > %d allowed (%s)" % (c, len(got[c]), allowed.get(name, {}).get(c, 0),
                                                 "; ".join("line %s %s" % (ln, w) for ln, w in got[c][:6]))
                    for c in mod.CATS if len(got[c]) > allowed.get(name, {}).get(c, 0)]
            ok(not over, "%s: %s is inside its allowance" % (stem, name), over)
    mod = load(os.path.join(sdir, "check-plaintext.py"), [ROOT])
    p = os.path.join(tmp, "PlantText.qml")
    with open(p, "w", encoding="utf-8") as fh:
        fh.write(PLANT_TEXT)
    ok(len(mod.scan_file(p, "PlantText.qml")) > 0, "check-plaintext.py catches a planted rich text of an outside string")
    for name in FILES:
        got = mod.scan_file(os.path.join(ROOT, name), name)
        ok(not got, "plaintext: %s prints every outside string as plain text" % name, got[:4])
    r = subprocess.run([sys.executable, "-B", os.path.join(sdir, "check-contrast.py"), ROOT], capture_output=True, text=True)
    ok(r.returncode == 0, "contrast: the theme's floors hold", (r.stdout + r.stderr)[-500:])


# ── 3. no personal string ────────────────────────────────────────────────────────────────────────
def part_personal(tmp):
    gate = os.path.join(REPO, "scripts", "check-personal.py")
    allow = os.path.join(REPO, "scripts", "personal-allow.txt")
    if not (os.path.exists(gate) and os.path.exists(allow)):
        print("SKIP  personal strings: scripts/check-personal.py is not beside this tree (a shell tree outside its checkout)")
        return

    def run(extra=None):
        top = tempfile.mkdtemp(dir=tmp)
        os.makedirs(os.path.join(top, "scripts"))
        os.makedirs(os.path.join(top, "quickshell"))
        shutil.copy(allow, os.path.join(top, "scripts", "personal-allow.txt"))
        for name in FILES:
            shutil.copy(os.path.join(ROOT, name), os.path.join(top, "quickshell", name))
        if extra:
            with open(os.path.join(top, "quickshell", "Planted.qml"), "w", encoding="utf-8") as fh:
                fh.write(extra)
        r = subprocess.run([sys.executable, "-B", gate, "--root", top], capture_output=True, text=True)
        return r.returncode, r.stdout + r.stderr
    # a private-network style address is one of the gate's own patterns: nothing personal needs writing here
    rc, out = run("import QtQuick\nItem { property string host: \"100.%d.0.7\" }\n" % 64)
    ok(rc == 1 and "Planted.qml" in out, "the public-tree gate catches a planted address", out[-300:])
    rc, out = run()
    ok(rc == 0, "no personal string in the sixteen files", out[-700:])


# ── 4. the centerpieces: shell ────────────────────────────────────────────────────────────
def part_setpage():
    q = Qml("SetPage.qml")
    # ── the API every page stands on is as it was ──
    ok(q.has(r"default property alias body:\s*column\.data") and q.has(r"property string title:\s*\"\"") and q.has(r"property string blurb:\s*\"\"")
       and q.has(r"property int colMax:\s*Theme\.wColumn") and q.has(r"property int gutter:\s*Theme\.s9") and q.has(r"property var roomLive:\s*null")
       and q.has(r"property real tone:\s*0\.35"), "SetPage: the page API is unchanged (title, blurb, tone, colMax, gutter, roomLive, the body slot)")
    ok(q.has(r"signal reshown\(\)") and q.has(r"function fail\(msg\)") and q.has(r"function clearFail\(msg\)") and q.has(r"function track\(code, msg\)")
       and q.has(r"readonly property real scrollFraction\s*:"), "SetPage: reshown, the failure notes and the scroll position are still there")
    rev = q.after(r"\bfunction reveal\s*\(it\)")
    ok(rev and "page.isScroller(p)" in rev and "flick.contentY" in rev and q.has(r"function onActiveFocusItemChanged\(\)\s*\{\s*page\.revealFocus\(\);\s*\}"),
       "SetPage: Tab into a control out of view still brings it into view")
    ok(q.has(r"heading:\s*qsTr\(\"Also in %1\"\)\.arg\(page\.kinOf\)") and q.has(r"onActivated:\s*Bus\.openSettings\(kt\.modelData\.key\)"),
       "SetPage: the neighbours of the page still stand at its foot")
    # ── the hero's state: read, never typed ──
    ok(q.has(r"property bool ownStage:\s*false"), "SetPage: a page may say it brings its own stage (ownStage, off unless said)")
    ok(q.has(r"readonly property var heroEntry:\s*\{[^}]*=== undefined[^}]*=== null[^}]*\? null : e;"),
       "SetPage: the catalogue entry is read once and safely (a page opened without one has none)")
    hold = q.after(r"\bfunction holdsHero\s*\(it, depth\)")
    ok(hold and q.has(r"it\.isSetHero === true", hold) and q.has(r"page\.holdsHero\(it\.item, depth\)", hold)
       and q.has(r"depth <= 0", hold) and q.has(r"page\.holdsHero\(k\[i\], depth - 1\)", hold),
       "SetPage: a hero is found where pages keep it (itself, in a Loader, inside the card it opens with), and the search has a floor")
    card = q.after(r"readonly property Item heroCard\s*:")
    ok(card and q.has(r"page\.holdsHero\(k\[i\], 5\)", card) and q.has(r"i < 8", card) and q.has(r"readonly property bool hasHero:\s*page\.heroCard !== null"),
       "SetPage: the part of the body that holds the hero is known (hasHero follows it)")
    ok(q.has(r"readonly property bool heroStrip:\s*Theme\.mxBleed && !page\.ownStage && !page\.hasHero && page\.heroEntry !== null"),
       "SetPage: the strip is drawn only where the page has no stage of its own (one focal point, never two)")
    place = q.after(r"readonly property var heroPlace\s*:")
    ok(place and q.has(r"SettingsCatalog\.inCategory\(e\.cat\)", place) and q.has(r"all\[i\]\.key === e\.key", place) and q.has(r"out\.at = i \+ 1", place),
       "SetPage: the page's place in its room is counted from the catalogue")
    ok(q.has(r"readonly property string heroKicker:\s*page\.kinOf \+ \(page\.heroPlace\.of > 1 \?") and q.has(r"readonly property string heroLead:\s*page\.blurb !== \"\" \? page\.blurb"),
       "SetPage: the kicker is the room and the place; the lead is the page's own blurb")
    live = q.after(r"readonly property string heroLive\s*:")
    ok(live and q.has(r"page\.roomLive\.of\(e\.key\)", live) and q.has(r"!e \|\| !page\.roomLive", live),
       "SetPage: the live line is the window's own SetLive line for this page (nothing without it)")
    ok(q.has(r"readonly property string kinOf:\s*\{\s*var e = page\.heroEntry, c = e \? SettingsCatalog\.category\(e\.cat\) : null; return c \? c\.title : \"\"; \}"),
       "SetPage: the room's name is read the way it was, through the one safe read of the entry")
    # ── the strip ──
    hero = q.obj("pageHero")
    ok(hero and q.has(r"visible:\s*page\.heroStrip", hero) and q.has(r"Accessible\.role:\s*Accessible\.Heading", hero)
       and q.has(r"Accessible\.name:\s*page\.heroKicker", hero), "SetPage: the strip is there, shown by heroStrip, and is read out as a heading")
    halo, kick, lead, pill, livet = q.obj("heroHalo"), q.obj("heroKickerText"), q.obj("heroLeadText"), q.obj("heroPill"), q.obj("heroLiveText")
    ok(halo and halo in hero and q.has(r"\bSetGlyph\s*\{", halo) and q.has(r"name:\s*page\.heroGlyph", halo)
       and q.has(r"border\.color:\s*heroHov\.hovered \? Theme\.wineGraph : Theme\.wineLine", halo) and q.has(r"Behavior on border\.color\s*\{[^}]*Theme\.durHover", halo),
       "SetPage: the page's glyph stands in a ring of the wine line that wakes under the pointer (T-0218)")
    ok(kick and kick in hero and q.has(r"text:\s*page\.heroKicker", kick) and q.has(r"caps:\s*true", kick), "SetPage: the kicker prints the room and the place, in small capitals")
    ok(lead and lead in hero and q.has(r"text:\s*page\.heroLead", lead) and q.has(r"maximumLineCount:\s*2", lead) and q.has(r"elide:\s*Text\.ElideRight", lead),
       "SetPage: the lead prints the page's own line (two lines at most, never cut mid-card)")
    ok(pill and pill in hero and q.has(r"visible:\s*page\.heroLive !== \"\"", pill) and livet and livet in pill and q.has(r"text:\s*page\.heroLive", livet)
       and "Theme.swaOkMi" in pill, "SetPage: the live pill shows what the page is doing now, and only when there is something to say")
    ok(q.has(r"width:\s*heroPillRow\.width \+ 2 \* Theme\.s5", pill) and q.has(r"heroPill\.most", livet) and not q.has(r"heroPill\.width", livet),
       "SetPage: the pill is as wide as its words (its width does not depend on itself)")
    ok(q.count(r"\bMbT\s*\{", hero) == 4 and not q.has(r"(?<![\w.])Text\s*\{", hero), "SetPage: every word of the strip is plain text (MbT)", q.count(r"\bMbT\s*\{", hero))
    ok(q.has(r"visible:\s*page\.blurb !== \"\" && Prefs\.settingsHelp && !page\.heroStrip"), "SetPage: the help line does not say the lead a second time")
    # ── the lights ──
    line = q.obj("heroLine")
    ok(line and q.has(r"visible:\s*Theme\.mxBleed", line) and q.count(r"Theme\.soften\(Theme\.swaPlumLit, 0\)", line) == 2
       and q.has(r"orientation:\s*Gradient\.Horizontal", line) and q.has(r"height:\s*1\b", line),
       "SetPage: the plum hairline is one pixel and fades out before both corners")
    ok(q.has(r"y:\s*frame\.y \+ \(page\.heroStrip \|\| page\.stageCard === null \? 0 : column\.y \+ page\.stageCard\.y\)", line),
       "SetPage: the hairline is the top light of the strip, or of the page's own stage")
    ok(q.has(r"readonly property Item stageCard:\s*\(page\.ownStage \|\| page\.heroCard === null\) \? page\.firstCard : page\.heroCard"),
       "SetPage: the stage is the one the page says it brings (the first thing in its body), else its own hero")
    st = q.obj("stageLight")
    ok(st and q.has(r"visible:\s*Theme\.mxBleed && stageLight\.card !== null && \(page\.hasHero \|\| page\.ownStage\)", st)
       and q.has(r"radius:\s*Theme\.r2", st) and q.has(r"Theme\.soften\(Theme\.swaPlumLit, 0\)", st) and q.has(r"Math\.min\(stageLight\.card\.height, \d+\)", st),
       "SetPage: a faint plum light falls over the page's stage and is gone by its foot")
    ok(st and q.code.find("id: stageLight") < q.code.find("id: frame") < q.code.find("id: pageHero"), "SetPage: the stage light lies under everything the page draws")
    cl = q.obj("cardLight")
    ok(cl and q.has(r"readonly property Item card:\s*page\.litCard", cl) and q.has(r"Behavior on y\s*\{[^}]*Theme\.durBase", cl)
       and q.has(r"Behavior on height\s*\{[^}]*Theme\.durBase", cl) and q.has(r"Behavior on opacity\s*\{[^}]*Theme\.durHover", cl)
       and q.has(r"opacity:\s*cardLight\.card \? 1 : 0", cl), "SetPage: ONE section light, which slides to the lit section on the theme's clock")
    ok(q.obj("cardLightBar") in cl and q.obj("cardLightHead") in cl and q.has(r"visible:\s*cardLight\.card !== page\.firstCard", q.obj("cardLightHead")),
       "SetPage: the light is a line down the section's edge and a hairline over its head (not over the page's own hairline)")
    ok(q.has(r"readonly property Item hoverCard:\s*frameHov\.hovered \? page\.cardUnder\(frameHov\.point\.position\.y\) : null")
       and q.has(r"readonly property Item litCard:\s*page\.hoverCard !== null \? page\.hoverCard : page\.focusCard"),
       "SetPage: the lit section is the one under the pointer, else the one the keyboard is in")
    under, of = q.after(r"\bfunction cardUnder\s*\(fy\)"), q.after(r"\bfunction cardOf\s*\(it\)")
    ok(under and q.has(r"fy - column\.y", under) and q.has(r"c\.visible && c\.height > 0", under) and of and q.has(r"p\.parent !== column", of),
       "SetPage: a section is a direct part of the page body (found from a height, or from an item inside it)")
    ok(q.has(r"page\.focusCard = page\.cardOf\(qw \? qw\.activeFocusItem : null\)") and q.count(r"function onActiveFocusItemChanged\(\)") == 2,
       "SetPage: the keyboard's section is followed beside the reveal (which is left as it was)")
    fr = q.obj("frame")
    ok(fr and q.has(r"HoverHandler\s*\{\s*id:\s*frameHov\s*\}", fr) and q.has(r"HoverHandler\s*\{\s*id:\s*heroHov\s*\}", hero),
       "SetPage: the pointer is watched passively (hover only: nothing is taken from the rows)")
    added = hero + line + st + cl
    ok(all((hero, line, st, cl)) and not re.search(r"\"#[0-9A-Fa-f]{3,8}\"|\"transparent\"|Qt\.rgba\(", added) and not re.search(r"Theme\.mb(K\d|Onyx|Jet|GlassFace|GlassFloor)\b", added)
       and not re.search(r"\b(MbPool|SetSlab|SeptSlab|StartSlab)\s*\{", added), "SetPage: the hero and its lights draw with tokens only, and no glass or pool of their own")
    ok(all((hero, line, st, cl)) and not re.search(r"\bduration:\s*\d", added) and not re.search(r"\bloops\s*:", added), "SetPage: every motion is on the theme's clock, and none loops")


def part_settings():
    q = Qml("Settings.qml")
    # ── what the window does is as it was ──
    ok(q.has(r"Binding\s*\{\s*target:\s*win;\s*property:\s*\"visible\";\s*value:\s*Bus\.settingsOpen\s*\}"), "Settings: the window is still shown through the Binding on Bus.settingsOpen")
    ipc = q.obj("ipcH")
    ok(ipc and q.has(r"target:\s*\"qmlsettings\"", ipc) and all(q.has(r"function %s\(" % f, ipc) for f in ("ready", "audit", "focus", "engage", "at", "dismiss", "state", "scroll")),
       "Settings: the IPC door keeps every function it had")
    ld = q.obj("pageLoader")
    ok(ld and all(q.has(r"\"%s\":" % k, ld) for k in ("entry", "tone", "colMax", "gutter", "roomLive")) and q.has(r"asynchronous:\s*true", ld)
       and q.has(r"active:\s*win\.visible \|\| pageKeep\.running", ld), "Settings: a page is still handed its entry, tone, measures and live lines, off the UI thread")
    # T-0242 (VER-0561): shown again, the protections read before are let go, and the answer comes from a run that begins then
    ok(q.has(r"SettingsStore\.flush\(\)") and q.has(r"function probeProtection\(\)\s*\{\s*win\.forgetProtection\(\);\s*win\.askProtection\(\);\s*\}")
       and q.has(r"function askProtection\(\)\s*\{\s*if \(protProbe\.running\) protProbe\.again = true; else protProbe\.running = true;\s*\}") and q.obj("machineFacts") and q.obj("protProbe"),
       "Settings: saving on hide and the machine facts are untouched; the protection probe lets go of the answer before it and asks anew")
    esc = q.after(r"focus:\s*true\s*Keys\.onEscapePressed:\s*function \(e\)")          # the surface's own (the search field has one too)
    order = [esc.find(t) for t in ('win.drawer !== ""', "win.searching", 'win.currentCategory !== ""', "Bus.settingsOpen = false")]
    ok(esc and all(p >= 0 for p in order) and order == sorted(order), "Settings: Esc still steps back one level at a time (drawer, search, page, close)")
    # ── the index light ──
    fl, light = q.obj("navFlick"), q.obj("navLight")
    ok(fl and q.has(r"property int hotIndex:\s*-1", fl) and light and light in fl, "Settings: the index has ONE light, and knows which entry it is on")
    ok(q.has(r"readonly property Item row:\s*navFlick\.hotIndex >= 0 \? navRep\.itemAt\(navFlick\.hotIndex\) : null", light)
       and q.has(r"visible:\s*Theme\.mxBleed", light) and q.has(r"opacity:\s*navLight\.row \? 1 : 0", light)
       and q.has(r"Behavior on y\s*\{[^}]*Theme\.durBase", light) and q.has(r"Behavior on opacity\s*\{[^}]*Theme\.durHover", light),
       "Settings: the index light goes to the entry and slides there on the theme's clock")
    ok(q.count(r"Theme\.soften\(Theme\.swaPlumLit, 0\)", light) == 2 and q.has(r"height:\s*1\b", light), "Settings: the index light is a plum hairline that fades before the entry's corners")
    ent = q.obj("navEntry")
    ok(ent and q.has(r"readonly property bool lit:\s*navHov\.hovered \|\| navRow\.activeFocus", ent) and q.has(r"HoverHandler\s*\{\s*id:\s*navHov\s*\}", ent),
       "Settings: an entry is lit by the pointer or by the keyboard")
    lit = q.after(r"\bonLitChanged:")
    ok(lit and q.has(r"if \(navEntry\.lit\)\s*navFlick\.hotIndex = navEntry\.index;", lit) and q.has(r"else if \(navFlick\.hotIndex === navEntry\.index\)\s*navFlick\.hotIndex = -1;", lit),
       "Settings: the light arrives with the pointer and leaves with it (an entry never clears another entry's light)")
    row = q.obj("navRow")
    ok(row and q.has(r"win\.openCategory\(navEntry\.modelData\.id\);\s*sidebar\.forceActiveFocus\(\);", row) and q.has(r"current:\s*win\.currentCategory === navEntry\.modelData\.id", row)
       and q.has(r"focusRing:\s*sidebar\.activeFocus && !search\.activeFocus && current", row), "Settings: an index entry opens its room and shows focus exactly as before")
    # ── the breadcrumb ──
    cr = q.obj("crumb")
    cl, cm = q.obj("crumbLight"), q.obj("crumbMark")
    ok(cr and cl and cl in cr and q.has(r"visible:\s*!crumb\.last", cl) and q.has(r"opacity:\s*crumbHov\.hovered \? 1 : 0", cl)
       and q.has(r"Behavior on opacity\s*\{[^}]*Theme\.durHover", cl) and "Theme.swaPlumLit" in cl, "Settings: a crumb that goes back wears a plum hairline under the pointer")
    ok(cm and cm in cr and q.has(r"visible:\s*crumb\.last && Theme\.mxBleed", cm) and q.has(r"Theme\.soften\(Theme\.swaPlumLit, 0\)", cm),
       "Settings: the open level carries the plum mark of where you are")
    ok(q.has(r"scale:\s*crumbTap\.pressed \? 0\.9\d+ : 1", cr) and q.has(r"Behavior on scale\s*\{[^}]*Theme\.durInstant", cr)
       and q.has(r"TapHandler\s*\{\s*id:\s*crumbTap;\s*enabled:\s*!crumb\.last;\s*onTapped:\s*win\.crumbGo\(crumb\.modelData\.to\)\s*\}", cr),
       "Settings: a crumb gives under the press and still goes where it went")
    go = q.after(r"\bfunction crumbGo\s*\(to\)")
    ok(go and q.has(r"to === \"home\"\)\s*win\.goHome\(\)", go) and q.has(r"to === \"cat\"\)\s*win\.goUp\(\)", go), "Settings: the crumbs lead home and one level up, as before")
    # ── the page's place ──
    pp = q.after(r"readonly property string pagePlace\s*:")
    ok(pp and q.has(r"!win\.currentPage \|\| !win\.hasLanding", pp) and q.has(r"SettingsCatalog\.inCategory\(win\.currentCategory\)", pp)
       and q.has(r"all\[i\]\.key === win\.currentKey", pp) and q.has(r"\(i \+ 1\) \+ \" / \" \+ all\.length", pp),
       "Settings: the open page's place in its room is counted from the catalogue (none on Home, a landing, a room of one)")
    hp = q.obj("headPlace")
    # T-0187 (owner, 2026-12-24: "keep subpage counters separate from those window buttons"): the pill no longer hangs on
    # the close button (`right: closeBtn.left`); it stands with the breadcrumb, and Settings has the four window buttons.
    ok(hp and hp in q.obj("headStrip") and q.has(r"visible:\s*Theme\.mxBleed && win\.pagePlace !== \"\"", hp) and q.has(r"left:\s*crumbRow\.right", hp)
       and not q.has(r"closeBtn", hp)
       and q.has(r"text:\s*win\.pagePlace", hp) and q.has(r"Accessible\.name:\s*win\.pagePlace", hp) and q.has(r"\bMbT\s*\{", hp),
       "Settings: the place is a small plum pill after the breadcrumb, in figures (the same in every language)")
    # T-0187: the close button is one of the window's four (WinBtn), the last of the row; the row carries the margin, and
    # the one action is said once (the part itself answers the tap, Space, Return and the screen reader with it).
    close, row = q.obj("closeBtn"), q.obj("winBtns")
    ok(close and row and close in row and q.has(r"kind:\s*\"close\"", close) and q.has(r"onAct:\s*Bus\.settingsOpen = false", close)
       and q.has(r"right:\s*parent\.right;\s*rightMargin:\s*Theme\.s3", row), "Settings: the close button is at the right end of the header and closes Settings")
    # ── the hairline over Home and over a room ──
    pl = q.after(r"\bcomponent PlumLine\s*:\s*Rectangle\b")
    ok(pl and q.count(r"Theme\.soften\(Theme\.swaPlumLit, 0\)", pl) == 2 and q.has(r"height:\s*1\b", pl) and q.has(r"orientation:\s*Gradient\.Horizontal", pl),
       "Settings: the plum hairline is one component (one pixel, fading before both corners)")
    hl, ll = q.obj("homeLine"), q.obj("landLine")
    ok(hl and q.has(r"visible:\s*Theme\.mxBleed", hl) and q.has(r"y:\s*homeCol\.y", hl) and q.has(r"x:\s*homeCol\.x \+ Theme\.s6", hl) and hl in q.obj("homeFlick"),
       "Settings: Home's hero wears the hairline")
    ok(ll and q.has(r"visible:\s*landHero\.active", ll) and q.has(r"y:\s*landCol\.y", ll) and ll in q.obj("landFlick") and q.obj("landHero"),
       "Settings: a room's hero wears the hairline (only while it has a hero)")
    sl = q.after(r"\bcomponent StageLight\s*:\s*Rectangle\b")
    hs, ls = q.obj("homeStage"), q.obj("landStage")
    ok(sl and q.has(r"radius:\s*Theme\.r2", sl) and q.has(r"Theme\.soften\(Theme\.swaPlumLit, 0\)", sl) and q.has(r"Theme\.soften\(Theme\.swaPlumLit, Theme\.stageLightA\)", sl),
       "Settings: the stage light is one component: a faint plum light that is gone by the hero's foot, at the hero's own corner")
    ok(hs and q.has(r"visible:\s*Theme\.mxBleed && homeHeroSlot\.height > 0", hs) and q.has(r"y:\s*homeCol\.y \+ homeHeroSlot\.y", hs)
       and q.has(r"Loader\s*\{\s*id:\s*homeHeroSlot;[^{]*sourceComponent:\s*SetHero\s*\{") and q.code.find("id: homeStage") < q.code.find("id: homeCol"),
       "Settings: Home's hero stands in the stage light (which lies under the column)")
    ok(ls and q.has(r"visible:\s*landHero\.active && landHero\.height > 0", ls) and q.has(r"y:\s*landCol\.y \+ landHero\.y", ls)
       and q.code.find("id: landStage") < q.code.find("id: landCol"), "Settings: a room's hero stands in the stage light")
    added = light + cl + cm + hp + pl + hl + ll + sl + hs + ls
    whole = all((light, cl, cm, hp, pl, hl, ll, sl, hs, ls))
    ok(whole and not re.search(r"\"#[0-9A-Fa-f]{3,8}\"|\"transparent\"|Qt\.rgba\(", added) and not re.search(r"Theme\.mb(K\d|Onyx|Jet|GlassFace|GlassFloor)\b", added)
       and not re.search(r"\b(MbPool|SetSlab|SeptSlab|StartSlab)\s*\{", added), "Settings: the new lights draw with tokens only, and no glass or pool of their own")
    ok(whole and not re.search(r"\bduration:\s*\d", added) and not re.search(r"\bloops\s*:", added), "Settings: every motion of the new lights is on the theme's clock, and none loops")
    # T-0187: the walk was the sidebar and the close button (two stops said in this file). The owner asked for the whole
    # window set in Settings, so help, minimise and maximise are stops now as well; each of the four is a WinBtn, which
    # says its own stop. This file says one (the sidebar), and nothing else was added.
    wbp = os.path.join(ROOT, "WinBtn.qml")
    wb = open(wbp, encoding="utf-8").read() if os.path.exists(wbp) else ""
    ok(q.count(r"activeFocusOnTab:\s*true") == 1 and len(re.findall(r"\bWinBtn\s*\{", q.obj("winBtns"))) == 4 and re.search(r"activeFocusOnTab:\s*btn\.visible", wb),
       "Settings: the keyboard walk has the sidebar and the window's four buttons, and no other stop", q.count(r"activeFocusOnTab:\s*true"))


# ── 4. the centerpieces: weather ──────────────────────────────────────────────────────────
# T-0109 test part: Weather.qml, the Atmospheric Forecast Centerpiece.
# Uses only the injected names: ok, Qml, read, re, os, ROOT.


def part_weather():
    q = Qml("Weather.qml")
    HEX = r"#[0-9A-Fa-f]{6}\b"
    KEYS = r"Keys\.onPressed:[^}]*Qt\.Key_Space[^}]*Qt\.Key_Return"

    def all_plain(body):
        return q.count(r"(?<![\w.])Text\s*\{", body) > 0 and q.count(r"(?<![\w.])Text\s*\{", body) == q.count(r"textFormat:\s*Text\.PlainText", body)

    # ── the stage's own state: derived from what the window already holds ──
    ok(q.has(r"readonly property bool stageRoomy\s*:\s*win\.height\s*>=\s*\d+"), "Weather: the stage knows when the window has room for it (stageRoomy reads the window's height)")
    ok(q.has(r"readonly property bool chipsOn\s*:\s*win\.stageRoomy\s*&&\s*win\.places\.length\s*>=\s*2"),
       "Weather: the city chips show for two or more saved places, and only where the stage has room")
    known = q.after(r"\bfunction known\s*\(")
    ok(known and all(t in known for t in ("null", "undefined", "isNaN")), "Weather: `known` turns away a reading that has not arrived (null, undefined, not a number)")
    delta = q.after(r"readonly property string feelDelta\s*:")
    ok(delta and q.has(r"!win\.known\(win\.now\.feel\)\s*\|\|\s*!win\.known\(win\.now\.temp\)", delta) and q.has(r"return\s*\"\"", delta),
       "Weather: the feels-like difference is empty until both the reading and the thermometer are known")
    vit = q.after(r"readonly property var vitals\s*:")
    ok(vit and re.findall(r"key:\s*\"(\w+)\"", vit) == ["feels", "humidity", "wind", "uv"], "Weather: the ribbon has four vitals: feels like, humidity, wind, UV",
       re.findall(r"key:\s*\"(\w+)\"", vit))
    ok(q.has(r"var n\s*=\s*win\.now\b", vit) and all(q.has(r"\bn\.%s\b" % f, vit) for f in ("feel", "hum", "wind", "uv", "dew", "dir")),
       "Weather: every vital is read from the reading the window already holds (now)")
    ok(q.has(r"value:\s*win\.n\(n\.feel\)", vit) and q.has(r"value:\s*win\.n\(n\.hum\)", vit) and q.has(r"value:\s*win\.n\(n\.wind\)", vit)
       and q.has(r"value:\s*win\.f1\(n\.uv\)", vit), "Weather: a vital's figure goes through the window's own formatters (an em dash for a missing reading)")
    ok(q.count(r"meter:\s*win\.known\([^)]*\)[^\n]*:\s*-1", vit) == 4, "Weather: a vital with no reading has no meter (each of the four guards its own)",
       q.count(r"meter:\s*win\.known\([^)]*\)[^\n]*:\s*-1", vit))
    ok(all(('label: qsTr("%s")' % w) in vit for w in ("Feels like", "Humidity", "Wind", "UV index")), "Weather: the vitals are named with the words the stat tiles already use")
    ok(q.has(r"word:\s*win\.dewWord\(n\.dew\)", vit) and q.has(r"win\.windWord\(n\.wind\)", vit) and q.has(r"win\.uvWord\(n\.uv\)", vit) and q.has(r"word:\s*win\.feelDelta", vit),
       "Weather: a vital's word is the app's own (dew comfort, wind strength, UV band, the feels-like difference)")
    ok(q.has(r"alert:\s*win\.known\(n\.uv\)\s*&&\s*Number\(n\.uv\)\s*>=\s*8", vit) and q.has(r"alert:\s*win\.known\(n\.wind\)\s*&&\s*win\.toMph\(Number\(n\.wind\)\)\s*>=\s*32", vit),
       "Weather: very high UV (8 and up) and strong wind (32 mph and up) are the two vitals that call for attention")

    # ── the city chip ──
    chip = q.after(r"\bcomponent CityChip\s*:\s*Item\b")
    ok(chip, "Weather: the city chip is one component")
    ok(q.has(r"readonly property var ov\s*:\s*win\.ovFor\(cc\.place\.name\)", chip) and q.has(r"text:\s*cc\.ov\s*\?\s*win\.deg\(cc\.ov\.temp\)\s*:\s*\"—\"", chip),
       "Weather: a chip shows its place's own temperature from the overview, or an em dash until it arrives")
    ok(q.has(r"readonly property bool current\s*:\s*cc\.place\.name\s*===\s*win\.shownName", chip)
       and q.has(r"readonly property bool lit\s*:\s*ccHov\.hovered\s*\|\|\s*cc\.current\s*\|\|\s*cc\.activeFocus", chip) and q.count(r"\bcc\.lit\b", chip) >= 3,
       "Weather: the chip of the place on show is lit, and so is the one under the pointer or the keys")
    ok(q.has(r"border\.color:\s*cc\.current\s*\?\s*Theme\.soften\(Theme\.swaPlumLit", chip), "Weather: the chosen chip wears the plum rim")
    ok(q.has(r"activeFocusOnTab:\s*true", chip) and q.has(r"Accessible\.role:\s*Accessible\.Button", chip) and q.has(r"Accessible\.onPressAction:\s*cc\.picked\(\)", chip)
       and q.has(KEYS, chip) and q.has(r"\bFocusRing\s*\{[^}]*active:\s*cc\.activeFocus", chip),
       "Weather: a chip is a real button (Tab, Space / Enter, a focus ring, a role and a name)")
    ok(q.has(r"scale:\s*ccTap\.pressed\s*\?\s*0\.9\d+\s*:\s*1", chip) and q.has(r"Behavior on scale\s*\{[^}]*Theme\.durInstant", chip), "Weather: a chip gives under the press, on the theme's clock")
    ok(q.has(r"TapHandler\s*\{\s*id:\s*ccTap;\s*onTapped:\s*cc\.picked\(\)", chip) and q.has(r"acceptedButtons:\s*Qt\.RightButton;\s*onTapped:\s*cc\.menuWanted\(\)", chip),
       "Weather: a tap picks the chip's place and a right-click asks for its menu")
    ok(all_plain(chip), "Weather: a chip prints its place's name as plain text (every Text in it)")
    chips = q.obj("cityChips")
    ok(chips and q.has(r"visible:\s*win\.chipsOn", chips) and q.has(r"model:\s*win\.chipsOn\s*\?\s*win\.places\s*:\s*\[\]", chips),
       "Weather: the head of the hero holds one chip for every saved place")
    ok(q.has(r"onPicked:\s*win\.activate\(chip\.modelData\.name\)", chips) and q.has(r"onMenuWanted:\s*\{\s*win\._menuTaken\s*=\s*true;\s*win\.placeMenu\(chip\.modelData\)", chips),
       "Weather: a chip shows its place through the window's own activate(), and opens the same place menu the rail has")
    ok(q.has(r"onActiveFocusChanged:\s*if\s*\(chip\.activeFocus\)\s*cityChips\.reveal\(chip\)", chips) and q.has(r"function reveal\s*\(", chips),
       "Weather: a chip the keys land on is scrolled into view")
    ok(not re.search(r"\b(locate|setHere|refresh)\s*\(|\bProcess\b|running\s*=", chip + chips), "Weather: a chip asks for nothing itself (no lookup, no fetch, no process of its own)")

    # ── the vital pill and its ribbon ──
    pill = q.after(r"\bcomponent VitalPill\s*:\s*Item\b")
    ok(pill, "Weather: the vital pill is one component")
    ok(q.has(r"readonly property bool blank\s*:\s*vp\.value\s*===\s*\"—\"", pill) and q.has(r"visible:\s*!vp\.blank\s*&&\s*vp\.unit\.length\s*>\s*0", pill)
       and q.has(r"color:\s*vp\.blank\s*\?\s*Theme\.swaTextLabel\s*:\s*Theme\.swaTextValue", pill), "Weather: a pill with no reading shows the em dash alone, dimmed, with no unit")
    track, fill = q.obj("vpTrack"), q.obj("vpFill")
    ok(track and track in pill and q.has(r"visible:\s*vp\.meter\s*>=\s*0", track), "Weather: the pill's meter is drawn only for a reading that has arrived")
    ok(fill and fill in track and q.has(r"width:\s*Math\.round\(parent\.width\s*\*\s*Math\.max\(0,\s*Math\.min\(1,\s*vp\.meter\)\)\)", fill)
       and q.has(r"Behavior on width\s*\{[^}]*Theme\.durSettle", fill) and q.has(r"color:\s*vp\.ink", fill), "Weather: the meter fills to the reading and eases there on the theme's clock")
    ok(q.has(r"readonly property color ink\s*:\s*vp\.alert\s*\?\s*Theme\.swaWarnMi\s*:\s*Theme\.swaAccInk", pill), "Weather: a vital that needs attention takes the look's own warm light (no colour of its own)")
    ok(q.has(r"activeFocusOnTab:\s*true", pill) and q.has(r"Accessible\.role:\s*Accessible\.Button", pill) and q.has(r"Accessible\.onPressAction:\s*vp\.tapped\(\)", pill)
       and q.has(KEYS, pill) and q.has(r"\bFocusRing\s*\{[^}]*active:\s*vp\.activeFocus", pill), "Weather: a pill is a real button (Tab, Space / Enter, a focus ring, a role and a name)")
    ok(q.has(r"scale:\s*vpTap\.pressed\s*\?\s*0\.9\d+\s*:\s*1", pill) and q.has(r"Behavior on scale\s*\{[^}]*Theme\.durInstant", pill)
       and q.has(r"opacity:\s*vp\.lit\s*\?\s*1\s*:\s*0", q.obj("vpWash")) and q.has(r"Behavior on opacity\s*\{[^}]*Theme\.durHover", q.obj("vpWash")),
       "Weather: a pill lights under the pointer and the keys, and gives under the press")
    ok(q.has(r"readonly property real wordRoom\s*:\s*vp\.width\s*-\s*vpLabel\.x\s*-\s*vpLabel\.implicitWidth", pill)
       and q.has(r"visible:\s*vp\.word\.length\s*>\s*0\s*&&\s*vpWord\.implicitWidth\s*<=\s*vp\.wordRoom", q.obj("vpWord")),
       "Weather: the pill's word is shown whole beside the name, or steps aside where it would not fit")
    ok(all_plain(pill), "Weather: a pill prints everything it is handed as plain text (every Text in it)")
    ribbon = q.obj("vitalsRibbon")
    ok(ribbon and q.has(r"visible:\s*hero\.footH\s*>\s*0", ribbon) and q.has(r"anchors\.bottom:\s*parent\.bottom", ribbon), "Weather: the vitals ribbon is the foot of the hero, and steps aside in a short window")
    ok(q.has(r"model:\s*win\.vitals\.length", ribbon) and q.has(r"readonly property var v\s*:\s*win\.vitals\[pill\.index\]", ribbon),
       "Weather: the four pills stay and each reads its own vital as it changes (the meter can ease, the focus is kept)")
    fed = [f for f in ("icon", "label", "value", "unit", "word", "meter", "alert") if q.has(r"\b%s:\s*pill\.v\.%s\b" % (f, f), ribbon)]
    ok(len(fed) == 7, "Weather: a pill is handed its sign, name, figure, unit, word, meter and alert", fed)
    ok(q.has(r"onTapped:\s*win\.setView\(\"details\"\)", ribbon) and q.has(r"readonly property var viewOrder\s*:\s*\[[^\]]*\"details\""),
       "Weather: a pill opens Details, a view the app has")
    ok(q.count(r"Theme\.swaPlumLit", ribbon) >= 3, "Weather: a plum hairline parts the reading from its vitals")

    # ── the hero itself ──
    hero = q.obj("hero")
    ok(hero and all(b and b in hero for b in (chips, ribbon)), "Weather: the chips and the ribbon are parts of the hero (one stage)")
    ok(q.has(r"readonly property bool grand\s*:\s*win\.stageRoomy\s*&&\s*!hero\.narrow", hero) and q.has(r"readonly property int headH\s*:\s*win\.chipsOn\s*\?", hero)
       and q.has(r"readonly property int footH\s*:\s*win\.stageRoomy\s*\?\s*\d+\s*:\s*0", hero), "Weather: the hero's head and foot follow the chips and the room the window has")
    ok(q.has(r"Layout\.preferredHeight:\s*184\s*\+\s*hero\.headH\s*\+\s*hero\.footH", hero), "Weather: without head and foot the hero is the 184 px it always was")
    ok(q.has(r"y:\s*Theme\.s5\s*\+\s*hero\.headH", hero) and q.has(r"anchors\.topMargin:\s*Theme\.s5\s*\+\s*hero\.headH", q.obj("moonBlock"))
       and q.has(r"anchors\.bottomMargin:\s*Theme\.s5\s*\+\s*hero\.footH", q.obj("heroRead")) and q.has(r"anchors\.bottomMargin:\s*Theme\.s3\s*\+\s*hero\.footH", hero),
       "Weather: the place, the moon, the reading and the freshness line stand between the head and the foot")
    ok(q.has(r"id:\s*heroTemp;[^\n]*text:\s*win\.n\(win\.now\.temp\);\s*size:\s*hero\.grand\s*\?\s*Theme\.tJumbo\s*:\s*Theme\.instTHero", hero),
       "Weather: the temperature is the one large reading of the stage (the look's jumbo size where there is room)")
    ok(q.has(r"onHeightChanged:\s*Qt\.callLater\(win\.placeBody\)", hero), "Weather: the sky's moon follows the hero's own moon when the stage changes height")
    accent, rim, dot = q.obj("heroAccent"), q.obj("heroRim"), q.obj("freshDot")
    ok(accent and accent in hero and q.count(r"Theme\.soften\(Theme\.swaPlumLit", accent) == 3 and q.has(r"orientation:\s*Gradient\.Horizontal", accent)
       and q.has(r"opacity:\s*heroHov\.hovered\s*\?", accent), "Weather: a plum hairline of light runs along the top of the stage and wakes under the pointer")
    ok(rim and rim in hero and q.has(r"visible:\s*Theme\.mxBleed", rim) and q.has(r"border\.color:\s*Theme\.soften\(heroHov\.hovered\s*\?\s*Theme\.wineGraph\s*:\s*Theme\.wineLine,\s*heroHov\.hovered\s*\?\s*Theme\.boardLineLitA\s*:\s*Theme\.boardLineA\)", rim)
       and q.has(r"radius:\s*Theme\.r2", rim), "Weather: under the black look the stage wears the Control Board's wine line at the card's own radius (T-0215: one line for every card)")
    ok(dot and dot in hero and q.has(r"win\.fetching\s*\?[^\n]*win\.offline\s*\?\s*Theme\.swaWarnMi\s*:\s*Theme\.swaOkMi", dot),
       "Weather: the freshness light is live for a current forecast, warm for a saved copy, dim while it updates")
    ok(not re.search(HEX, chip + pill + hero), "Weather: the stage draws with tokens only (no colour written out)")
    ok(q.has(r"implicitHeight:\s*880\b") and q.has(r"sizeKey:\s*\"nyxus-weather-2\"") and q.has(r"minimumSize:\s*Qt\.size\(820,\s*600\)"),
       "Weather: the window opens tall enough for the stage (and forgets the old saved size); its smallest size is unchanged")

    # ── the ribbons under the hero ──
    cell = q.after(r"\bcomponent HourCell\s*:\s*Item\b")
    light, turn = q.obj("hcLight"), q.obj("hcTurn")
    ok(light and light in cell and q.has(r"opacity:\s*hc\.first\s*\?\s*1\s*:\s*\(hcHov\.hovered\s*\|\|\s*hc\.lit\s*\?", light)
       and q.count(r"hc\.first\s*\?\s*Theme\.swaPlumLit\s*:\s*Theme\.swaTextValue", light) == 3 and q.has(r"Behavior on opacity\s*\{[^}]*Theme\.durHover", light),
       "Weather: an hour cell lights along its top; `now` wears the plum, always")
    strip = q.obj("hourStrip")
    ok(turn and turn in cell and q.has(r"visible:\s*hc\.dayTurn", turn) and q.has(r"dayTurn:\s*index\s*>\s*0\s*&&\s*String\(modelData\.t\)\.substr\(11,\s*2\)\s*===\s*\"00\"", strip),
       "Weather: the hourly ribbon marks midnight, where the next day begins")
    wk = q.obj("wkRow")
    ok(wk and q.has(r"function open\(\)\s*\{\s*win\.selDay\s*=\s*wkRow\.index;\s*win\.setView\(\"days\"\);\s*\}", wk) and q.has(r"TapHandler\s*\{\s*id:\s*wkTap;\s*onTapped:\s*wkRow\.open\(\)", wk),
       "Weather: a day of the week still opens that day in the ten-day view")
    ok(q.has(r"activeFocusOnTab:\s*true", wk) and q.has(KEYS, wk) and q.has(r"Accessible\.onPressAction:\s*wkRow\.open\(\)", wk) and q.has(r"\bFocusRing\s*\{[^}]*active:\s*wkRow\.activeFocus", wk),
       "Weather: a day of the week is reached with Tab and opened with Space / Enter, under a focus ring")
    ok(q.has(r"opacity:\s*wkRow\.lit\s*\?\s*1\s*:\s*0", q.obj("wkWash")) and q.has(r"color:\s*Theme\.swaPlumLit", q.obj("wkTick")) and q.has(r"opacity:\s*wkRow\.lit\s*\?\s*1\s*:\s*0", q.obj("wkTick"))
       and q.has(r"scale:\s*wkTap\.pressed\s*\?\s*0\.9\d+\s*:\s*1", wk), "Weather: a day lights under the pointer and the keys, wears a plum tick, and gives under the press")
    ok(q.has(r"acceptedButtons:\s*Qt\.RightButton;\s*onTapped:\s*\{\s*win\._menuTaken\s*=\s*true;\s*win\.dayMenu\(wkRow\.modelData,\s*wkRow\.index\)", wk)
       and all(q.has(p, wk) for p in (r"\bPopBar\s*\{", r"\bRangeBar\s*\{", r"win\.dayShort\(", r"win\.deg\(wkRow\.modelData\.lo\)", r"win\.deg\(wkRow\.modelData\.hi\)")),
       "Weather: a day keeps its right-click menu, its chance of rain, its range bar and its low and high")

    # ── what had to stay exactly as it was ──
    loc = q.after(r"\bfunction locate\s*\(force\)")
    ok(loc and q.has(r"if\s*\(locProc\.running\s*\|\|\s*\(win\.here\.on\s*===\s*false\s*&&\s*!force\)\)\s*return;", loc) and q.has(r"\[\"python3\",\s*win\.io\(\),\s*\"locate\"\]", loc),
       "Weather: locate() still stops at once when `My location` is off (the consent gate), unless it is forced by hand")
    ok(q.count(r"\bwin\.locate\(") == 2 and q.count(r"\bwin\.locate\(false\)") == 2, "Weather: the only callers of locate() are the two timers, and neither forces it",
       (q.count(r"\bwin\.locate\("), q.count(r"\bwin\.locate\(false\)")))
    here = q.after(r"\bfunction setHere\s*\(on\)")
    ok(here and q.has(r"SettingsStore\.setValue\(\"weather_auto_location\",\s*on\)", here) and q.has(r"\.concat\(on\s*\?\s*\[\"--allow\"\]\s*:\s*\[\]\)", here)
       and q.has(r"\"here\",\s*on\s*\?\s*\"on\"\s*:\s*\"off\"", here), "Weather: turning `My location` on is the one place consent is given (the shared setting, and --allow only then)")
    ok(q.count(r"\bwin\.setHere\(") == 2 and q.has(r"onTapped:\s*win\.setHere\(win\.here\.on\s*!==\s*true\)") and q.has(r"action:\s*function\s*\(\)\s*\{\s*win\.setHere\(false\);"),
       "Weather: consent is still asked for by the rail's own switch alone (and the place menu can only withdraw it)", q.count(r"\bwin\.setHere\("))
    args = q.after(r"\bfunction args\s*\(op,\s*extra\)")
    ok(args and q.has(r"if\s*\(!win\.alertsOn\)\s*a\.push\(\"--no-alerts\"\)", args), "Weather: with alerts switched off no request for them is made (--no-alerts)")
    ok(q.has(r"var fresh\s*=\s*win\.has\s*&&\s*at\s*>\s*0\s*&&\s*\(Date\.now\(\)\s*-\s*at\)\s*<\s*Math\.min\(win\.refreshMins,\s*15\)\s*\*\s*60000;\s*if\s*\(!fresh\)\s*win\.refresh\(\)"),
       "Weather: opening the window still does not go to the network while the saved forecast is fresh")
    ok(q.count(r"(?<![\w.])Process\s*\{") == 6 and sorted(re.findall(r"\bid:\s*(\w+Proc)\b", q.code)) == ["findProc", "hereProc", "locProc", "ovProc", "rdProc", "wxProc"]
       and not re.search(r"XMLHttpRequest|https?://", q.code), "Weather: the pass added no process and no request of its own (the same six helpers, nothing else)",
       sorted(re.findall(r"\bid:\s*(\w+Proc)\b", q.code)))
    ipc = q.obj("ipcH")
    ok(ipc and re.findall(r"\bfunction (\w+)\(", ipc) == ["ready", "engage", "dismiss", "refresh", "view", "place", "state"] and q.has(r"target:\s*\"weather\"", ipc),
       "Weather: the app's door (IPC) has the same seven calls", re.findall(r"\bfunction (\w+)\(", ipc))
    ok('qsTr("Each place is sent as a rounded point, nothing else.")' in q.code and 'qsTr("Use my location")' in q.code, "Weather: the rail still says what is sent, and still holds the `Use my location` switch")
    ok(q.count(r"\bvoid win\.tick;") == 3 and not re.search(r"(?<!void )\bwin\.tick;", q.code), "Weather: the three bindings that follow the 30 s clock still read it (as `void win.tick`, which the linter accepts)",
       q.count(r"\bvoid win\.tick;"))

    # ── the signs the stage names are drawn ──
    icons = read("NyxIcons.js")
    names = sorted(set(re.findall(r"icon:\s*\"(\w+)\"", vit)))
    gone = [n for n in names if not re.search(r"^\s*\"%s\"\s*:" % re.escape(n), icons, re.M)]
    ok(names == ["drop", "sun", "temp", "wind"] and not gone, "Weather: every sign the vitals name is drawn in the icon set", (names, gone))


# ── 4. the centerpieces: tasksphotos ──────────────────────────────────────────────────────
# T-0109 test part (fork tasksphotos): Tasks.qml and the Photos library (PhotosLibrary / PhotosGrid / PhotosCards).
# Uses only the injected names: ok, Qml, read, re, os, ROOT.

def part_tasks():
    # Tasks.qml is NOT a to-do app: it is the taskbar's model (pinned apps merged with the open windows), a Singleton
    # with nothing on screen. The checklist the brief describes (done / remaining, due dates, the pin) is NotesTasks.qml,
    # which is not in this ticket. So there is no stage to put here, and this part holds the file to what it is.
    q = Qml("Tasks.qml")
    ok(q.has(r"\A\s*pragma Singleton\b") and q.has(r"^Singleton\s*\{", q.code[q.code.find("\nSingleton"):].lstrip("\n")),
       "Tasks: the file is the taskbar's model, a Singleton (pinned apps and open windows), not a to-do list")
    visual = re.findall(r"(?<![\w.])(Rectangle|Text|Item|Row|Column|RowLayout|ColumnLayout|Repeater|ListView|MouseArea|TapHandler|HoverHandler|SmoothRect)\s*\{", q.bare)
    ok(not visual, "Tasks: it draws nothing (a centerpiece written here would be shown by nobody)", visual[:4])
    ok(not re.search(r"(?<![\w.])(done|due|priority|checked|completed|remaining)\b", q.bare),
       "Tasks: it holds no to-do field (done, due, priority): a progress bar here would count made-up data")
    ok(os.path.exists(os.path.join(ROOT, "NotesTasks.qml")) and "- [ ]" in read("NotesTasks.qml"),
       "Tasks: the checklist of the brief lives in NotesTasks.qml (every `- [ ]` of every note), outside this ticket")
    for fn in ("_assemble", "activate", "menuFor", "pinApp", "unpinApp", "movePin", "minimizeToplevel", "raiseToplevel", "windowListFor", "doorExec"):
        ok(q.has(r"\bfunction %s\s*\(" % re.escape(fn)), "Tasks: the model still has %s()" % fn)
    door = q.after(r"\bfunction doorExec\s*\(")
    ok(q.has(r"nyxus-default-app browser; exec chromium", door) and q.has(r"nyxus-default-app terminal; exec ghostty", door),
       "Tasks: the Web and Terminal pins still open the chosen default app")
    sett = q.after(r"\bfunction isQmlSettingsWindow\s*\(")
    ok(q.has(r"id === \"io\.nyxus\.settings\"\)\s*return false", sett), "Tasks: the Settings pin still refuses the other product's window")
    menu = q.after(r"\bfunction menuFor\s*\(")
    ok(q.has(r"Close all %1 windows…", menu) and q.has(r"why:\s*\"asks-itself\"", menu) and q.has(r"Yes, close them all", menu),
       "Tasks: closing every window of an app still asks first")
    ok(q.has(r"movetoworkspacesilent special:minimized,address:"), "Tasks: a window is still put away by its own address")


def part_photos():
    lib, grid, cards = Qml("PhotosLibrary.qml"), Qml("PhotosGrid.qml"), Qml("PhotosCards.qml")
    hexes = r"\"#[0-9A-Fa-f]{3,8}\""

    # ── the library: the gallery stage ──
    pool = lib.after(r"\bcomponent PlumPool\s*:\s*Rectangle\b")
    ok(pool and lib.count(r"Theme\.calTodayPool", pool) >= 2 and not re.search(hexes, pool),
       "Photos: the emblem's pool is the look's own velvet plum, with no colour written by hand")
    pill = lib.after(r"\bcomponent StatPill\s*:\s*Item\b")
    ok(pill, "Photos: a figure of the collection is one component (StatPill)")
    ok(lib.has(r"activeFocusOnTab:\s*sp\.door", pill) and lib.has(r"Accessible\.role:\s*sp\.door\s*\?\s*Accessible\.Button", pill)
       and lib.has(r"Keys\.onPressed:", pill) and lib.has(r"Qt\.Key_Space", pill) and lib.has(r"\bFocusRing\s*\{[^}]*active:\s*sp\.activeFocus", pill),
       "Photos: a pill with a section behind it is a real button (Tab, Space / Enter, a focus ring, a role)")
    ok(lib.has(r"HoverHandler\s*\{[^}]*enabled:\s*sp\.door", pill) and lib.has(r"TapHandler\s*\{[^}]*enabled:\s*sp\.door", pill),
       "Photos: a pill that is only a readout (size, years) takes no pointer and no press")
    ok(lib.has(r"scale:\s*spTap\.pressed\s*\?\s*0\.9\d+\s*:\s*1", pill) and lib.has(r"Behavior on scale\s*\{[^}]*Theme\.durInstant", pill),
       "Photos: a pill gives under the press, on the theme's clock")
    ok(lib.has(r"readonly property bool lit\s*:\s*spHov\.hovered\s*\|\|\s*sp\.current\s*\|\|\s*sp\.activeFocus", pill) and lib.count(r"\bsp\.lit\b", pill) >= 3,
       "Photos: the pointer, the keyboard and the open section light a pill (rim, glyph, label)")
    ok(lib.has(r"opacity:\s*sp\.current\s*\?\s*1", pill) and lib.has(r"Behavior on opacity\s*\{[^}]*Theme\.durHover", pill)
       and lib.has(r"Theme\.calTodayPool", pill), "Photos: a pill stands on velvet plum, deepest on the section that is open")
    ok(lib.count(r"(?<![\w.])Text\s*\{", pill) == lib.count(r"textFormat:\s*Text\.PlainText", pill) == 2,
       "Photos: both lines of a pill are plain text")
    ok(bool(pill) and not re.search(r"\blv\.", pill) and not re.search(hexes, pill), "Photos: a pill is handed everything it shows, and writes no colour by hand")

    stats = lib.after(r"\breadonly property var heroStats\s*:")
    ok(stats and lib.has(r"lv\.lib\.counts", stats) and lib.has(r"if\s*\(!c\.ok\)\s*return out", stats),
       "Photos: the ribbon reads the library's own counts, and shows nothing until they are in")
    ok(all(lib.has(r"\bc\.%s\b" % f, stats) for f in ("photos", "videos", "fav", "placeNames", "size", "first", "last")) and lib.has(r"lv\.lib\.albums", stats),
       "Photos: photos, videos, favourites, albums, places, size and the years are the figures the library already holds")
    doors = set(re.findall(r"\bsec:\s*\"(\w+)\"", stats))
    rail = set(re.findall(r"PhotosNav\s*\{[^}]*\bsec:\s*\"(\w+)\"", lib.code))
    ok(doors == {"all", "videos", "fav", "albums", "places"} and doors <= rail,
       "Photos: every pill that opens something opens a section the sidebar has", sorted(doors - rail))
    words = re.findall(r"qsTr\(\"([^\"]+)\"\)", stats)
    ok(len(words) >= 8 and all(lib.code.count('qsTr("%s")' % w) >= 2 for w in set(words)),
       "Photos: the ribbon adds no string the library did not already hold", [w for w in set(words) if lib.code.count('qsTr("%s")' % w) < 2])
    opener = lib.after(r"\bfunction heroOpen\s*\(")
    ok(lib.has(r"lv\.lib\.open\(sec\)", opener) and lib.has(r"lv\.focusGrid\(\)", opener) and lib.has(r"if\s*\(!sec\.length\)\s*return", opener),
       "Photos: a pill opens its section the way the sidebar does, and hands the keys back to the grid")
    ribbon = lib.obj("statRibbon")
    ok(ribbon and lib.has(r"Repeater\s*\{\s*model:\s*lv\.heroStats", ribbon) and lib.has(r"delegate:\s*StatPill\s*\{", ribbon),
       "Photos: the ribbon draws one pill per figure")
    ok(lib.has(r"current:\s*pill\.door\s*&&\s*lv\.lib\.section\s*===\s*pill\.modelData\.sec\s*&&\s*!lv\.lib\.query\.length", ribbon)
       and lib.has(r"onTapped:\s*lv\.heroOpen\(pill\.modelData\.sec\)", ribbon) and lib.has(r"door:\s*pill\.modelData\.sec\.length\s*>\s*0", ribbon),
       "Photos: a pill is lit while its section is the one open, and a tap opens it")
    ok(lib.has(r"readonly property bool fits\s*:\s*pill\.y\s*<\s*1", ribbon) and lib.has(r"enabled:\s*pill\.fits", ribbon) and lib.has(r"Accessible\.ignored:\s*!pill\.fits", ribbon) and lib.has(r"opacity:\s*pill\.fits\s*\?\s*1\s*:\s*0", ribbon),
       "Photos: a pill the line has no room for is neither shown, reachable nor read out")
    crest = lib.obj("heroCrest")
    ok(crest and lib.has(r"\bPlumPool\s*\{", crest) and lib.has(r"SetGlyph\s*\{[^}]*name:\s*lv\.heroGlyph", crest),
       "Photos: the section's emblem is its glyph on the plum pool")
    glyphs = lib.after(r"\breadonly property var heroGlyphs\s*:")
    ok(rail and all(re.search(r"\b%s\s*:\s*\"" % re.escape(s) if "-" not in s else r"\"%s\"\s*:" % re.escape(s), glyphs) for s in rail)
       and lib.has(r"lv\.heroGlyphs\[lv\.lib\.section\]"), "Photos: every section of the sidebar has an emblem", sorted(rail))
    rule = lib.obj("heroRule")
    ok(rule and lib.count(r"Theme\.calTodayPool", rule) >= 2 and lib.has(r"id:\s*heroRun\b[^}]*Theme\.durSettle", rule)
       and lib.has(r"function onSectionChanged\(\)\s*\{\s*if\s*\(!Theme\.stillMotion\)\s*heroRun\.restart\(\)", rule),
       "Photos: a plum hairline runs out under the header once for each section opened, and stands still under Reduce motion")
    stage = lib.obj("galleryStage")
    ok(stage and lib.has(r"visible:\s*lv\.heroRoomy", stage) and lib.has(r"visible:\s*lv\.heroRoomy", crest)
       and lib.has(r"readonly property bool heroRoomy\s*:\s*lv\.height\s*>=\s*\d+"), "Photos: the stage steps aside in a window too short for it")
    at = lambda pat: (lambda m: m.start() if m else -1)(re.search(pat, lib.code))
    ok(0 < at(r"\bid:\s*search\b") < at(r"\bid:\s*galleryStage\b") < at(r"\bAppSeg\s*\{") < at(r"\bid:\s*gridLoader\b"),
       "Photos: the stage stands between the header and the view row, over the pictures")
    # what had to stay as it was
    ok(lib.has(r"function askTrash\(paths\)\s*\{\s*if\s*\(paths\.length\)\s*\{\s*lv\.trashAsk = paths;\s*trashSheet\.shown = true;")
       and lib.has(r"onPrimary:\s*\{\s*trashSheet\.shown = false;\s*lv\.lib\.trashPaths\(lv\.trashAsk\);"),
       "Photos: moving pictures to Recently Deleted still asks first")
    purge = lib.obj("purgeSheet")
    ok(lib.has(r"primaryDanger:\s*true", purge) and lib.has(r"lv\.lib\.purge\(lv\.purgeAsk\)", purge), "Photos: deleting for good is still its own danger sheet")
    ok(lib.has(r"if\s*\(lv\.ownDrag\)\s*return;") and lib.has(r"if\s*\(u\.indexOf\(\"file://\"\)\s*===\s*0\)\s*lv\.lib\.importFrom\("),
       "Photos: a drop still imports local files only, and never the grid's own drag")
    ok(lib.has(r"extraKey:\s*function\s*\(k, m\)\s*\{\s*return lv\.key\(k, m\);\s*\}") and lib.has(r"onOpenIndex:\s*function\s*\(i\)\s*\{\s*lv\.openSelection\(i\);"),
       "Photos: the grid is still handed the library's keys and its open")
    ok(lib.has(r"textFormat:\s*Text\.PlainText\s*text:\s*lv\.lib\.title") and lib.has(r"textFormat:\s*Text\.PlainText\s*text:\s*lv\.subtitle"),
       "Photos: the header's title and line are still plain text (an album's name is an outside string)")

    # ── the grid: one light for the hand, one for the keys, the date groups ──
    cell = grid.after(r"\bfunction cellRect\s*\(")
    ok(cell and grid.has(r"g\.rowOf\[i\]", cell) and grid.has(r"r\.cells\[c\]\.i\s*===\s*i", cell) and grid.has(r"h:\s*r\.ch", cell),
       "Photos: a picture's place is read from the grid's own layout (rows and cells)")
    hov = grid.after(r"\breadonly property var hoverRect\s*:")
    ok(hov and grid.has(r"g\.hoverIndex\s*>=\s*0", hov) and grid.has(r"g\.hoverMemory\s*>=\s*0", hov) and grid.has(r"g\.hoverCard\s*!==\s*null", hov),
       "Photos: the hover frame follows a picture, a month or year card, and an On-this-day memory")
    ok(grid.has(r"g\.lib\.sel\[it\[0\]\]\s*===\s*true\)\s*\?\s*null", hov), "Photos: a selected picture keeps its own ring; the hover frame leaves it alone")
    light = grid.obj("tileLight")
    ok(light and grid.count(r"\bid:\s*tileLight\b") == 1 and light not in grid.obj("list"),
       "Photos: there is ONE hover frame for the whole grid (none per tile: 60 000 pictures stay cheap)")
    ok(grid.has(r"readonly property var at\s*:\s*g\.hoverRect", light) and grid.has(r"y:\s*tileLight\.fy\s*-\s*list\.contentY", light)
       and grid.has(r"onAtChanged:\s*if\s*\(tileLight\.at\)", light), "Photos: the frame is placed by geometry, scrolls with the pictures and keeps its last place while it fades")
    ok(grid.has(r"readonly property bool on\s*:[^\n]*!g\.banding\s*&&\s*!g\.sweeping\s*&&\s*!g\.dragging", light) and grid.has(r"opacity:\s*tileLight\.on\s*\?\s*1\s*:\s*0", light)
       and grid.has(r"Behavior on opacity\s*\{[^}]*Theme\.durHover", light), "Photos: the frame comes and goes on the theme's hover time, and steps back for a sweep, a band or a drag")
    ok(grid.has(r"border\.color:\s*Theme\.soften\(Theme\.swaTextValue,", light) and grid.count(r"Theme\.calTodayPool", light) >= 2 and grid.has(r"radius:\s*tileLight\.fr", light),
       "Photos: the frame is a ring of the lettering's light on the tile's own curve, with a plum-ended line along its foot")
    key = grid.obj("keyLight")
    ok(key and grid.has(r"readonly property var at\s*:\s*g\.cursorRect", key) and grid.has(r"readonly property var cursorRect\s*:\s*\(g\.activeFocus\s*&&\s*g\.cursor\s*>=\s*0\)"),
       "Photos: the keyboard's light is on the picture the keys are on, and only while the grid has the keys")
    ok(grid.has(r"function onCursorChanged\(\)\s*\{\s*if\s*\([^)]*!Theme\.stillMotion\)\s*keyLand\.restart\(\)", key) and grid.has(r"id:\s*keyLand\b[^}]*Theme\.durSettle", key),
       "Photos: the light lands once each time the keys move, and stands still under Reduce motion")
    ok(bool(light) and bool(key) and not re.search(r"\b(MouseArea|TapHandler|HoverHandler|DragHandler)\s*\{", light + key) and not re.search(hexes, light + key),
       "Photos: both lights only draw (the one mouse layer still answers every pointer question), with tokens only")
    head = grid.obj("headRule")
    ok(head and grid.has(r"readonly property bool now\s*:\s*g\.mode\s*===\s*\"days\"\s*&&\s*rowItem\.modelData\.title\s*===\s*qsTr\(\"Today\"\)", head)
       and grid.has(r"headHover\.containsMouse", head) and grid.has(r"Behavior on width\s*\{[^}]*Theme\.durHover", head) and grid.count(r"Theme\.calTodayPool", head) >= 2,
       "Photos: every date group stands on a plum hairline; today's is the stronger one and it runs further under the hand")
    ok(grid.has(r"textFormat:\s*Text\.PlainText", grid.around(r"text:\s*rowItem\.modelData\.count\b")), "Photos: a group's count is plain text")
    tick = grid.obj("memoTick")
    ok(tick and grid.has(r"g\.hoverMemory\s*===\s*memo\.index", tick) and grid.has(r"Theme\.calTodayPool", tick), "Photos: a memory's kicker has its plum tick, longer under the hand")
    ma = grid.obj("ma")
    ok(all(grid.has(r"\b%s:\s*function" % h, ma) for h in ("onPositionChanged", "onPressed", "onReleased", "onDoubleClicked", "onWheel"))
       and grid.count(r"(?<![\w.])MouseArea\s*\{") == 3, "Photos: the grid's one mouse layer is as it was (no new pointer area)")
    ok(grid.has(r"hovered:\s*g\.hoverIndex\s*===\s*tileD\.modelData\.i") and grid.has(r"cursor:\s*g\.cursor\s*===\s*tileD\.modelData\.i\s*&&\s*g\.activeFocus")
       and grid.has(r"selected:\s*tileD\.it\.length\s*>\s*0\s*&&\s*g\.lib\.sel\[tileD\.it\[0\]\]\s*===\s*true"), "Photos: a tile is still told its hover, its cursor and its selection")
    ok(grid.has(r"case Qt\.Key_Escape:\s*if\s*\(g\.lib\.selCount\s*>\s*0\s*\|\|\s*g\.lib\.selecting\)") and grid.has(r"g\.openIndex\(g\.libIndex\(g\.cursor\)\)"),
       "Photos: the grid's keys (Enter opens, Esc clears the selection) are untouched")

    # ── the cards: albums, folders, people ──
    cd = cards.obj("cd")
    ok(cd and cards.has(r"activeFocusOnTab:\s*true", cd) and cards.has(r"Accessible\.role:\s*Accessible\.Button", cd)
       and cards.has(r"Accessible\.name:\s*cd\.isNew\s*\?\s*qsTr\(\"New album\"\)\s*:\s*String\(cd\.modelData\.name", cd),
       "Photos: an album, folder or person card is a real button with a name of its own")
    keys = cards.after(r"Keys\.onPressed:\s*function\s*\(ev\)")
    ok(keys and cards.has(r"Qt\.Key_Space", keys) and cards.has(r"Qt\.Key_Return", keys) and cards.has(r"cd\.act\(\)", keys)
       and all(cards.has(r"Qt\.Key_%s\b" % k, keys) for k in ("Left", "Right", "Up", "Down")) and cards.count(r"cd\.stepTo\(", keys) == 4,
       "Photos: Space / Enter opens a card and the arrows walk the grid of cards")
    ok(cards.has(r"Qt\.Key_Menu\s*&&\s*!cd\.isNew", keys) and cards.has(r"cards\.context\(cd\.modelData,", keys), "Photos: the Menu key opens a card's menu")
    act = cards.after(r"\bfunction act\s*\(")
    ok(cards.has(r"if\s*\(cd\.isNew\)\s*cards\.create\(\);\s*else\s*cards\.picked\(cd\.modelData\)", act)
       and cards.has(r"id:\s*cdTap\s*acceptedButtons:\s*Qt\.LeftButton\s*onTapped:\s*cd\.isNew\s*\?\s*cards\.create\(\)\s*:\s*cards\.picked\(cd\.modelData\)", cd),
       "Photos: the keyboard does exactly what the click does (the click itself is as it was)")
    step = cards.after(r"\bfunction stepTo\s*\(")
    ok(cards.has(r"to\s*<\s*0\s*\|\|\s*to\s*>=\s*gv\.count", step) and cards.has(r"gv\.positionViewAtIndex\(to,\s*GridView\.Contain\)", step)
       and cards.has(r"gv\.itemAtIndex\(to\)", step) and cards.has(r"forceActiveFocus\(\)", step), "Photos: a step stays inside the grid and brings the next card into view")
    ok(cards.has(r"onActiveFocusChanged:\s*if\s*\(cd\.activeFocus\)\s*gv\.positionViewAtIndex\(cd\.index,\s*GridView\.Contain\)", cd),
       "Photos: the view follows the keyboard, so the ring is never off screen")
    ok(cards.has(r"readonly property bool lit\s*:\s*cd\.hot\s*\|\|\s*cd\.activeFocus", cd) and cards.count(r"\bcd\.lit\b", cd) >= 4,
       "Photos: the pointer, a drag held over it and the keyboard light a card (frame, foot light, count)")
    frame = cards.obj("cardLight")
    ok(frame and cards.has(r"opacity:\s*cd\.lit\s*\?\s*1\s*:\s*0", frame) and cards.has(r"Behavior on opacity\s*\{[^}]*Theme\.durHover", frame)
       and cards.has(r"radius:\s*cd\.artRadius", frame) and cards.has(r"!drop\.containsDrag", frame) and frame in cards.obj("art"),
       "Photos: a lit card wears a luminous frame on its picture's own curve (round for a face), and yields to the drop ring")
    ok(cards.has(r"FocusRing\s*\{[^}]*anchors\.margins:\s*cd\.artInset\s*\+\s*Theme\.focusRingGap[^}]*active:\s*cd\.activeFocus[^}]*radius:\s*Math\.max\(0,\s*cd\.artRadius\s*-\s*Theme\.focusRingGap\)", cards.obj("art")),
       "Photos: the keyboard's ring sits inside the picture, so the grid's edge never cuts it flat")
    foot = cards.obj("cardFoot")
    ok(foot and cards.count(r"Theme\.calTodayPool", foot) >= 3 and cards.count(r"\bcd\.lit\b", foot) >= 2 and cards.has(r"Behavior on width\s*\{[^}]*Theme\.durHover", foot),
       "Photos: a line of light, velvet plum at its ends, runs out under a lit card")
    ok(cards.has(r"scale:\s*cdTap\.pressed\s*\?\s*0\.9\d+\s*:\s*1", cd) and cards.has(r"Behavior on scale\s*\{[^}]*Theme\.durInstant", cd), "Photos: a card gives under the press")
    drop = cards.obj("drop")
    ok(cards.has(r"enabled:\s*cards\.albums\s*&&\s*!cd\.isNew\s*&&\s*!cd\.isSmart", drop) and cards.has(r"u\.indexOf\(\"file://\"\)\s*===\s*0", drop),
       "Photos: pictures can still be dropped only on a real album, and only as local files")
    ok(cards.has(r"textFormat:\s*Text\.PlainText\s*text:\s*cd\.modelData\.name\s*\|\|\s*\"\"") and cards.count(r"qsTr\(\"New album\"\)") >= 2,
       "Photos: a card's name is still plain text, and the cards add no new string")
    ok(not re.search(hexes, cards.code) and not re.search(hexes, grid.code) and not re.search(hexes, lib.code),
       "Photos: no colour is written out by hand in the library, the grid or the cards")
    for q in (lib, grid, cards):
        ok(not re.search(r"(?<![\w.])(Process|FileView|XMLHttpRequest|Socket)\s*\{", q.bare), "Photos: %s starts no process and reads no file of its own" % q.name)


# ── 4. the centerpieces: archive ──────────────────────────────────────────────────────────
# T-0109 test part: the Vault & Archive Inspector centerpiece (Archive.qml, ArchiveCard.qml, ArchivePreview.qml).
# Uses only the injected names: ok, Qml, read, re, os, ROOT.

def _plain_everywhere(q, who, needles, least):
    """Every Text whose own text: binding holds one of `needles` says PlainText itself."""
    bad, seen = [], 0
    for m in re.finditer(r"(?<![\w.])Text\s*\{", q.code):
        a = m.end() - 1
        depth, b = 0, a
        while b < len(q.bare):
            if q.bare[b] == "{":
                depth += 1
            elif q.bare[b] == "}":
                depth -= 1
                if depth == 0:
                    break
            b += 1
        body = q.code[a:b + 1]
        own = re.sub(r"\{[^{}]*\}", "{}", body[1:-1])          # one level of nested blocks blanked: the Text's own lines
        t = re.search(r"(?<![\w.])text\s*:\s*([^\n]+(?:\n\s+[:?][^\n]+)*)", own)
        if not t:
            continue
        if any(n in t.group(1) for n in needles):
            seen += 1
            if not re.search(r"textFormat\s*:\s*Text\.PlainText", own):
                bad.append(t.group(1).strip()[:70])
    ok(seen >= least and not bad, "%s: every Text that prints a member's name, a path or the author's own words is plain text (%d of them)" % (who, seen), bad[:4])


def part_archive():
    q = Qml("Archive.qml")

    # ── what the stage reads ──
    has = q.after(r"\bfunction vaultHas\s*\(")
    ok(has and q.has(r"undefined", has) and q.has(r"null", has) and q.has(r"isNaN", has) and q.has(r">=\s*0", has),
       "Archive: a figure counts as reported only when the listing really gave a number (not undefined, null, NaN or negative)")
    ok(q.has(r"readonly property string vaultType\s*:\s*win\.hasArch\s*&&[^\n]*win\.arch\.kind[^\n]*toUpperCase\(\)\s*:\s*\"—\""),
       "Archive: the archive type is the listing's own kind, an em dash when it gave none")
    ok(q.has(r"readonly property int vaultItems\s*:\s*win\.all\.length"), "Archive: the item count is counted from the members the listing returned")
    ratio = re.search(r"readonly property real vaultRatio\s*:(.*?)\n\s*readonly property", q.code, re.S)
    ok(ratio and all(t in ratio.group(1) for t in ("win.vaultHas(win.arch.bytes)", "win.vaultHas(win.arch.unpacked)", "> 0", ": -1"))
       and q.has(r"Number\(win\.arch\.bytes\)\s*/\s*Number\(win\.arch\.unpacked\)", ratio.group(1)),
       "Archive: packed over unpacked is worked out only from two reported sizes, and is 'not known' (-1) otherwise")
    ok(q.has(r"readonly property string vaultSaved\s*:\s*win\.vaultRatio\s*>=\s*0\s*\?[^\n]*:\s*\"—\""),
       "Archive: the saving is an em dash when the ratio is not known")
    pills = q.after(r"readonly property var vaultPills\s*:")
    ok(pills and q.has(r"if\s*\(!win\.hasArch\)\s*return\s*\[\]", pills), "Archive: no archive, no pills")
    for key, feed, what in (("type", r"win\.vaultType", "the archive type"), ("items", r"win\.vaultItems", "the item count"),
                            ("packed", r"win\.sizeText\(win\.vaultHas\(a\.bytes\)\s*\?\s*Number\(a\.bytes\)\s*:\s*-1\)", "the compressed size"),
                            ("unpacked", r"win\.sizeText\(win\.vaultHas\(a\.unpacked\)\s*\?\s*Number\(a\.unpacked\)\s*:\s*-1\)", "the expanded size"),
                            ("saved", r"win\.vaultSaved", "the saving")):
        ok(q.has(r"key:\s*\"%s\"[^}]*value:\s*[^}]*%s" % (key, feed), pills), "Archive: a micro-pill carries %s (%s)" % (what, key))
    ok(q.has(r"if\s*\(a\.locked\s*===\s*true\)\s*out\.push\(\{[^}]*key:\s*\"locked\"[^}]*warm:\s*true", pills),
       "Archive: a locked archive adds a caution pill, and only a locked one")
    ok(q.has(r"Number\(a\.volumes\)\s*>\s*1\)\s*out\.push\(\{[^}]*key:\s*\"parts\"", pills), "Archive: a split set adds a parts pill")
    size = q.after(r"\bfunction sizeText\s*\(")
    ok(q.has(r"n === undefined \|\| n === null \|\| n < 0\)\s*return\s*\"—\"", size), "Archive: a size nobody reported still prints as an em dash")

    # ── the stage ──
    stage = q.obj("vaultStage")
    ok(stage, "Archive: the vault stage is there")
    ok(q.has(r"visible:\s*win\.hasArch\s*&&\s*vaultStage\.roomy", stage) and q.has(r"readonly property bool roomy\s*:\s*win\.height\s*>=\s*\d+", stage),
       "Archive: the stage shows for an open archive and steps aside in a short window")
    stats = q.after(r"(?<![\w.])AppStats\s*\{")
    ok(stats and q.has(r"visible:\s*win\.hasArch\s*&&\s*!vaultStage\.visible", stats) and q.has(r"model:\s*win\.stats", stats),
       "Archive: the plain stat strip takes the stage's place when it steps aside (the figures are never lost)")
    ok(0 < q.code.find("id: vaultStage") < q.code.find("AppStats {") < q.code.find("AppBar {") < q.code.find("id: listBox"),
       "Archive: the stage stands over the bench (before the toolbar and the list)")
    ok(q.has(r"activeFocusOnTab:\s*true", stage) and q.has(r"Accessible\.role:\s*Accessible\.Button", stage) and q.has(r"Accessible\.name:", stage)
       and q.has(r"Keys\.onPressed:", stage) and q.has(r"Qt\.Key_Space", stage) and q.has(r"Qt\.Key_Return", stage),
       "Archive: the stage is a real button (Tab, Space / Enter, a role and a name)")
    ok(q.count(r"win\.sheet\s*=\s*\"props\"", stage) >= 3 and q.has(r"acceptedButtons:\s*Qt\.RightButton;\s*onTapped:\s*win\.moreMenu\(\)", stage),
       "Archive: a tap, Enter or a screen reader's press opens Properties; a right-click opens the archive's menu")
    ok(q.has(r"\bFocusRing\s*\{[^}]*active:\s*vaultStage\.activeFocus", stage), "Archive: the stage wears the focus ring while the keys are on it")
    ok(q.has(r"readonly property bool lit\s*:\s*vaultHov\.hovered\s*\|\|\s*vaultStage\.activeFocus", stage) and q.count(r"\bvaultStage\.lit\b", stage) >= 5,
       "Archive: hover and focus light the stage (rim, hairline, crest, kind line, gauge)", q.count(r"\bvaultStage\.lit\b", stage))
    ok(q.has(r"scale:\s*vaultTap\.pressed\s*\?\s*0\.9\d+\s*:\s*1", stage) and q.has(r"Behavior on scale\s*\{[^}]*Theme\.durInstant", stage),
       "Archive: the stage gives under the press, on the theme's clock")
    hair = q.obj("vaultHairline")
    ok(hair and "Theme.swaPlumLit" in hair and q.has(r"orientation:\s*Gradient\.Horizontal", hair) and q.has(r"Behavior on opacity\s*\{[^}]*Theme\.durHover", hair)
       and hair in stage, "Archive: a plum hairline runs along the top of the stage and wakes with it")
    crest = q.obj("vaultCrest")
    ok(crest and q.has(r"name:\s*win\.arch\.locked\s*===\s*true\s*\?\s*\"lock\"\s*:\s*\"box\"", crest) and "Theme.swaPlumLit" in crest,
       "Archive: the crest is the archive's box on a pool of plum, a lock while it is locked")
    name = q.obj("vaultName")
    ok(name and q.has(r"textFormat:\s*Text\.PlainText", name) and q.has(r"text:\s*String\(win\.arch\.name\s*\|\|\s*\"\"\)", name)
       and q.has(r"font\.pixelSize:\s*Theme\.tHead", name), "Archive: the archive's name heads the stage, as plain text")
    kind = q.obj("vaultKind")
    ok(kind and q.has(r"win\.arch\.label\s*\|\|\s*win\.vaultType", kind) and "win.vaultWhen" in kind and q.has(r"textFormat:\s*Text\.PlainText", kind),
       "Archive: beside the name, what kind of archive it is and when it was last changed")
    row = q.obj("vaultPillRow")
    ok(row and q.has(r"model:\s*win\.vaultPills", row) and q.has(r"delegate:\s*VaultPill\s*\{", row)
       and all(q.has(p, row) for p in (r"kicker:\s*modelData\.label", r"value:\s*modelData\.value", r"warm:\s*modelData\.warm\s*===\s*true", r"stageLit:\s*vaultStage\.lit")),
       "Archive: the pill row draws one pill per entry of the list and hands each what it shows")
    gauge, fill = q.obj("vaultGauge"), q.obj("vaultFill")
    ok(gauge and q.has(r"visible:\s*win\.vaultRatio\s*>=\s*0", gauge) and fill and fill in gauge
       and q.has(r"width:\s*parent\.width\s*\*\s*Math\.max\(0,\s*win\.vaultRatio\)", fill) and q.has(r"Behavior on width\s*\{[^}]*Theme\.durSettle", fill),
       "Archive: the pack line fills as far as packed is of unpacked, eases there, and is not drawn when that is not known")
    pill = q.after(r"\bcomponent VaultPill\s*:\s*Item\b")
    ok(pill and q.has(r"Accessible\.role:\s*Accessible\.StaticText", pill) and q.has(r"Accessible\.name:[^\n]*vp\.kicker[^\n]*vp\.value", pill),
       "Archive: a pill reads as one phrase to a screen reader")
    ok(q.count(r"textFormat:\s*Text\.PlainText", pill) == q.count(r"(?<![\w.])Text\s*\{", pill) == 2 and q.has(r"text:\s*vp\.kicker", pill) and q.has(r"text:\s*vp\.value", pill),
       "Archive: a pill prints its kicker and its figure as plain text")
    ok(q.has(r"color:\s*vp\.warm\s*\?\s*win\.warm\s*:", pill) and q.has(r"readonly property bool lit\s*:\s*vpHov\.hovered", pill) and q.count(r"\bvp\.lit\b", pill) >= 3,
       "Archive: a caution pill wears the app's warm tone, and a pill lifts under the pointer")
    ok(stage and pill and not re.search(r"#[0-9A-Fa-f]{6}\b", stage + pill) and not re.search(r"\"transparent\"", stage + pill),
       "Archive: the stage and its pills draw with tokens only (no colour written out)")
    new_strings = set(re.findall(r"qsTr\(\"((?:[^\"\\]|\\.)*)\"", q.src[q.src.find("THE VAULT STAGE (T-0109): what the banner"):q.src.find("// ── choosing")]
                                 + q.src[q.src.find("id: vaultStage"):q.src.find("AppStats {")]))
    rest = (q.src[:q.src.find("THE VAULT STAGE (T-0109): what the banner")] + q.src[q.src.find("// ── choosing"):q.src.find("id: vaultStage")]
            + q.src[q.src.find("AppStats {"):])
    ok(new_strings and all(('qsTr("%s")' % s) in rest for s in new_strings),
       "Archive: the stage adds no string the file did not already hold", sorted(s for s in new_strings if ('qsTr("%s")' % s) not in rest))

    bh = q.obj("benchHairline")
    ok(bh and "Theme.swaPlumLit" in bh and q.has(r"opacity:\s*win\.dropOver\s*\?\s*1\s*:\s*\(benchHov\.hovered\s*\?", bh)
       and q.has(r"Behavior on opacity\s*\{[^}]*Theme\.durHover", bh) and q.has(r"onDropped:\s*function\s*\(drop\)\s*\{\s*win\.dropOver\s*=\s*false;\s*if\s*\(win\.ownDrag\)\s*return;"),
       "Archive: the empty bench wears the plum hairline, which burns while something is held over it (the drop itself is handled as before)")

    # ── the rows ──
    rw = q.around(r"\bid:\s*row\b")
    light, ring, body = q.obj("rowLight"), q.obj("rowRing"), q.obj("rowBody")
    ok(light and light in rw and q.has(r"opacity:\s*rowMouse\.pressed\s*\?\s*1\s*:\s*\(rowMouse\.containsMouse\s*\?", light)
       and q.has(r"Behavior on opacity\s*\{[^}]*Theme\.durHover", light) and "Theme.swaPlumLit" in light,
       "Archive: a row lights along its foot under the pointer")
    ok(ring and ring in rw and q.has(r"(?<![\w.])FocusRing\s*\{\s*id:\s*rowRing", rw)
       and q.has(r"active:\s*row\.isCur\s*&&\s*keyHost\.activeFocus\s*&&\s*win\.renaming\s*!==\s*row\.modelData\.p", ring),
       "Archive: the row the keys are on wears the focus ring (while the list has the keyboard, not while it is renamed)")
    ok(body and body in rw and q.has(r"scale:\s*rowMouse\.pressed\s*&&\s*!rowMouse\.drag\.active\s*&&[^\n]*\?\s*0\.9\d+\s*:\s*1", body)
       and q.has(r"Behavior on scale\s*\{[^}]*Theme\.durInstant", body), "Archive: a row gives under the press, never while it is dragged out")

    # ── the logic that had to stay ──
    ex = q.after(r"\bfunction runExtract\s*\(")
    ok(q.has(r"\"--policy\",\s*o\.policy", ex) and q.has(r"if\s*\(j\.clash\)", ex) and q.has(r"defaultId:\s*\"both\"", ex)
       and all(('id: "%s"' % i) in ex for i in ("both", "newer", "replace", "skip")) and q.has(r"if\s*\(!id\.length\)\s*\{\s*win\.say\(", ex),
       "Archive: unpacking still asks before any file is replaced (Keep both is the default, no answer unpacks nothing)")
    quick = q.after(r"\bfunction extractQuick\s*\(")
    ok(q.has(r"policy:\s*\"ask\"", quick) and q.has(r"mode:\s*\"smart\"", quick), "Archive: Extract here still asks on a clash")
    ok(q.count(r"environment:\s*\(\{\s*\"NYXUS_ARCH_PW\":\s*win\.(?:opening\.)?pw\b") >= 5 and q.has(r"property string pw:\s*\"\"") and not q.has(r"\"--password\"|\"-p\"\s*,\s*win\.(?:opening\.)?pw"),
       "Archive: the password still travels in the helper's environment, never on a command line")
    ren = q.after(r"\bfunction commitRename\s*\(")
    ok(q.has(r"name\.indexOf\(\"/\"\)\s*>=\s*0\)\s*\{\s*win\.say\(", ren), "Archive: a new name with a slash in it is still refused")
    ok(q.count(r"\"--\",\s*win\.arch\.path\]") >= 5, "Archive: member names are still handed to the helper after `--` (never read as options)",
       q.count(r"\"--\",\s*win\.arch\.path\]"))
    ok(q.has(r"Drag\.active:\s*rowMouse\.drag\.active\s*&&\s*win\.stagedUris\.length\s*>\s*0\s*&&\s*win\.stagedKey\s*===\s*win\.stageKeyNow\(\)")
       and q.has(r"enabled:\s*win\.canEdit\s*&&\s*!win\.ownDrag"), "Archive: drag out and drop in are wired as before")
    ipc = q.obj("ipcH")
    ok(ipc and all(q.has(r"function %s\(" % f, ipc) for f in ("ready", "engage", "at", "dismiss", "compress", "extract", "state", "click", "key", "menu", "open", "go", "sort", "sheetOpen", "cancel"))
       and q.has(r"target:\s*\"archive\"", ipc), "Archive: every door of the `archive` IPC target is still there")
    _plain_everywhere(q, "Archive", ("win.leaf(row.modelData.p)", "win.parentOf(row.modelData.p)", "prow.modelData", "win.dropHint", "win.progFile", "win.busy",
                                     "win.pendingOpen", "srcRow.modelData)", "win.arch.name", "win.filter)", "win.exDest", "win.mkDest", "win.notice",
                                     "node.modelData.name", "crumb.modelData.name"), 15)
    for sheet, icon in (("make", r"win\.mkFrom\.length\s*\?\s*\"refresh\"\s*:\s*\"box\""), ("extract", r"\"dl\""),
                        ("props", r"win\.arch\.locked\s*===\s*true\s*\?\s*\"lock\"\s*:\s*\"info\""), ("mkdir", r"\"folder\"")):
        ok(q.has(r"shown:\s*win\.sheet\s*===\s*\"%s\"\s*\n\s*icon:\s*%s" % (sheet, icon)), "Archive: the %s sheet names its crest" % sheet)


def part_archive_card():
    q = Qml("ArchiveCard.qml")
    ok(q.has(r"property string icon:\s*\"box\""), "ArchiveCard: a card has a crest glyph (the archive's box unless the caller names another)")
    crest = q.obj("cardCrest")
    ok(crest and q.has(r"visible:\s*card\.icon\.length\s*>\s*0", crest) and q.has(r"name:\s*card\.icon\.length\s*\?\s*card\.icon\s*:", crest)
       and "Theme.swaPlumLit" in crest, "ArchiveCard: the crest stands on a pool of plum, and is not drawn when no glyph is named")
    head = q.obj("cardHead")
    ok(head and crest in head and q.has(r"text:\s*card\.title", head) and q.has(r"text:\s*card\.subtitle", head)
       and q.count(r"textFormat:\s*Text\.PlainText", head) == 2, "ArchiveCard: the crest heads the card beside its title and subtitle (both plain text)")
    hair = q.obj("cardHairline")
    frame = q.obj("frame")
    ok(hair and hair in frame and "Theme.swaPlumLit" in hair and q.has(r"x:\s*Theme\.r3", hair) and q.has(r"width:\s*parent\.width\s*-\s*2\s*\*\s*Theme\.r3", hair)
       and q.has(r"Behavior on opacity\s*\{[^}]*Theme\.durHover", hair), "ArchiveCard: a plum hairline runs along the top of the card and is gone before its corners")
    seam = q.obj("cardSeam")
    col = q.obj("col")
    ok(seam and seam in col and 0 < col.find("id: cardHead") < col.find("id: cardSeam") < col.find("id: body") < col.find("id: btnRow"),
       "ArchiveCard: a seam parts the head from the controls, and the buttons stay at the foot")
    ok(q.has(r"scale:\s*0\.9\d+\s*\+\s*0\.0\d+\s*\*\s*card\._p", frame) and q.has(r"Behavior on _p\s*\{[^}]*Theme\.durOpen"),
       "ArchiveCard: the card settles into place as it rises, on the theme's clock")
    ok(q.has(r"readonly property bool lit\s*:\s*frameHov\.hovered", frame) and q.count(r"\bframe\.lit\b") >= 3, "ArchiveCard: the card's light wakes under the pointer")
    ok(q.count(r"(?<![\w.])StartSlab\s*\{") == 1 and not re.search(r"(?<![\w.])(MbPool|SeptPane|WidgetGlass|GlassMaterial)\s*\{", q.code),
       "ArchiveCard: the card is still one slab (the stage adds no second surface)")
    # the modal contract
    ok(q.has(r"Keys\.onEscapePressed:\s*function\s*\(ev\)\s*\{\s*card\.cancelled\(\);\s*ev\.accepted\s*=\s*true") and
       q.has(r"Keys\.onReturnPressed:\s*function\s*\(ev\)\s*\{\s*card\.accepted\(\)") and q.has(r"Keys\.onPressed:\s*function\s*\(ev\)\s*\{\s*ev\.accepted\s*=\s*true"),
       "ArchiveCard: Esc cancels, Enter accepts, and every other key is still swallowed by the open card")
    ok(q.has(r"default property alias content:\s*body\.data") and q.has(r"property alias buttons:\s*btnRow\.data")
       and q.has(r"MouseArea\s*\{\s*anchors\.fill:\s*parent;\s*acceptedButtons:\s*Qt\.AllButtons;\s*onClicked:\s*card\.cancelled\(\)"),
       "ArchiveCard: the caller's content and buttons go where they went, and a click on the scrim still cancels")
    ok(not re.search(r"#[0-9A-Fa-f]{6}\b", q.code) and not re.search(r"\"transparent\"", q.code), "ArchiveCard: tokens only (no colour written out)")


def part_archive_preview():
    # T-0246: the stage that looks inside a file is its own part, drawn by the pane and by the dock under the list. What was
    # asked of the pane's stage is asked of that part, and the pane must stand it on its own file and its own light.
    q = Qml("ArchivePreview.qml")
    s = Qml("ArchivePeekStage.qml")
    peek = q.after(r"\bArchivePeekStage\s*(?=\{)")
    ok(peek and all(q.has(p, peek) for p in (r"host:\s*pv\.host", r"entry:\s*pv\.entry", r"peek:\s*pv\.peek", r"loading:\s*pv\.loading", r"lit:\s*pv\.lit")),
       "Preview: the pane stands the shared stage on its own file, answer and light", peek[:300] if peek else "")
    ok(q.has(r"readonly property bool lit\s*:\s*pvHov\.hovered") and q.has(r"HoverHandler\s*\{\s*id:\s*pvHov") and q.count(r"\bpv\.lit\b") + s.count(r"\bstage\.lit\b") >= 8 and s.count(r"\bstage\.lit\b") >= 4,
       "Preview: the whole pane lights under the pointer (rim, hairline, crest, stage, badge, picture edge, pack line)", (q.count(r"\bpv\.lit\b"), s.count(r"\bstage\.lit\b")))
    ok(s.has(r"readonly property string ext\s*:[^\n]*!stage\.isDir\s*\?\s*String\(stage\.host\.extOf\(stage\.entry\.p\)\)\.toUpperCase\(\)"),
       "Preview: the badge's kind is the member's own extension (a folder has none)")
    ok(q.has(r"readonly property real fullSize\s*:[^\n]*pv\.host\.sizeOf\(pv\.entry\)") and
       q.has(r"readonly property real packedSize\s*:[^\n]*pv\.host\.hasPacked\s*\?\s*Number\(pv\.host\.packedOf\(pv\.entry\)\)\s*:\s*-1"),
       "Preview: the sizes are the host's own arithmetic, and a tar (no packed size per member) reads as not known")
    ok(q.has(r"readonly property real packRatio\s*:\s*pv\.fullSize\s*>\s*0\s*&&\s*pv\.packedSize\s*>=\s*0\s*\?[^\n]*pv\.packedSize\s*/\s*pv\.fullSize[^\n]*:\s*-1"),
       "Preview: packed over unpacked is worked out only when both are known")
    badge = s.after(r"readonly property string badge\s*:")
    ok(badge and s.has(r"if\s*\(!stage\.entry\s*\|\|\s*!stage\.host\)\s*return\s*\"\"", badge) and s.has(r"stage\.host\.sizeText\(", badge) and s.has(r"stage\.ext\.substring\(0,\s*\d+\)", badge),
       "Preview: the badge says the kind (kept short) and the size, and nothing when no member is chosen")
    hair = q.obj("stageHairline")
    ok(hair and "Theme.swaPlumLit" in hair and q.has(r"opacity:\s*pv\.lit\s*\?", hair) and q.has(r"Behavior on opacity\s*\{[^}]*Theme\.durHover", hair),
       "Preview: a plum hairline runs along the top of the pane")
    pool = q.obj("crestPool")
    ok(pool and q.has(r"Theme\.soften\(Theme\.swaPlumLit,\s*pv\.lit\s*\?", pool), "Preview: the member's crest stands on a pool of plum that lifts under the pointer")
    stage = s.code
    ok(stage and all(s.has(p, stage) for p in (r"visible:\s*stage\.kind\s*===\s*\"text\"\s*&&\s*!stage\.loading", r"visible:\s*stage\.kind\s*===\s*\"image\"\s*&&\s*!stage\.loading",
                                                 r"visible:\s*stage\.loading\s*\|\|\s*stage\.locked\s*\|\|")),
       "Preview: the stage still holds the three looks (text, picture, everything else)")
    img = s.obj("peekImage")
    ok(img and img in stage and s.has(r"opacity:\s*status\s*===\s*Image\.Ready\s*\?\s*1\s*:\s*0", img) and s.has(r"Behavior on opacity\s*\{[^}]*Theme\.dur\w+", img)
       and s.has(r"sourceSize\.width:\s*640", img) and s.has(r"asynchronous:\s*true", img),
       "Preview: a picture comes up as it loads (still decoded small and off the main thread)")
    edge = s.obj("pictureEdge")
    ok(edge and edge in stage and s.has(r"visible:\s*peekImage\.visible\s*&&\s*peekImage\.status\s*===\s*Image\.Ready", edge)
       and s.has(r"width:\s*Math\.round\(peekImage\.paintedWidth\)", edge) and s.has(r"height:\s*Math\.round\(peekImage\.paintedHeight\)", edge),
       "Preview: a hairline marks where the picture ends, sized to the picture as painted")
    sb = s.obj("stageBadge")
    ok(sb and sb in stage and s.has(r"visible:\s*stage\.badge\.length\s*>\s*0\s*&&\s*!stage\.loading", sb) and s.has(r"text:\s*stage\.badge", sb)
       and s.has(r"textFormat:\s*Text\.PlainText", sb) and s.has(r"elide:\s*Text\.ElideRight", sb),
       "Preview: the stage wears its micro-badge (plain text, never wider than the stage)")
    meter, fill = q.obj("packMeter"), q.obj("packFill")
    ok(meter and q.has(r"visible:\s*pv\.packRatio\s*>=\s*0", meter) and fill and fill in meter
       and q.has(r"width:\s*parent\.width\s*\*\s*Math\.max\(0,\s*pv\.packRatio\)", fill) and q.has(r"Behavior on width\s*\{[^}]*Theme\.durSettle", fill),
       "Preview: the pack line fills as far as the member packed, and is not drawn when that is not known")
    fact = q.around(r"\bid:\s*fact\b")
    ok(q.has(r"visible:\s*fact\.index\s*>\s*0", fact) and q.count(r"textFormat:\s*Text\.PlainText", fact) == 2
       and q.has(r"text:\s*fact\.modelData\.value", fact) and q.has(r"model:\s*pv\.entry\s*&&\s*pv\.host\s*\?\s*pv\.host\.factsOf\(pv\.entry\)"),
       "Preview: the facts are ruled, come from the host's own list, and a method or CRC from the archive prints as plain text")
    empty = q.obj("emptyCrest")
    ok(empty and "Theme.swaPlumLit" in empty and q.has(r"name:\s*\"eye\"", empty) and q.has(r"visible:\s*!pv\.entry"),
       "Preview: nothing chosen is a centerpiece (the eye on a pool of plum)")
    # what had to stay
    ok(s.has(r"readonly property bool locked\s*:\s*!!stage\.entry\s*&&\s*stage\.entry\.e\s*===\s*1\s*&&\s*stage\.host\s*&&\s*stage\.host\.pw\.length\s*===\s*0")
       and s.has(r"visible:\s*stage\.locked\s*\n\s*small:\s*true;\s*icon:\s*\"key\"") and s.has(r"stage\.host\.askPassword\(false,"),
       "Preview: a locked member still shows nothing until the password is typed")
    ok(s.has(r"readOnly:\s*true") and s.has(r"textFormat:\s*TextEdit\.PlainText"), "Preview: a text member is still shown read-only and as plain text")
    ok(q.has(r"enabled:\s*pv\.host\s*&&\s*pv\.host\.idle\s*\n\s*onClicked:\s*pv\.host\.activate\(pv\.entry,\s*true\)")
       and q.has(r"onClicked:\s*\{\s*pv\.host\.pickOnly\(pv\.entry\.p\);\s*pv\.host\.extractQuick\(\);\s*\}"),
       "Preview: Open and Extract call the same host actions, only while the app is idle")
    counts = [(x.count(r"(?<![\w.])Text\s*\{"), x.count(r"textFormat:\s*Text\.PlainText")) for x in (q, s)]
    ok(all(n == plain for n, plain in counts) and sum(n for n, _ in counts) >= 8, "Preview: every Text in the pane and its stage is plain text", counts)
    ok(not any(re.search(r"#[0-9A-Fa-f]{6}\b", x.code) or re.search(r"\"transparent\"", x.code) for x in (q, s)), "Preview: tokens only (no colour written out)")


# ── 4. the centerpieces: seta ─────────────────────────────────────────────────────────────
# T-0109 test part "seta": the centerpiece stages of Settings > Appearance, About and Sound.
# Uses only the injected names: ok, Qml, read, re, os, ROOT.


def _seta_region(q, first_pat, stage_id):
    """(start, end) in q.code of a stage: from its first helper property to the end of the stage object."""
    m = re.search(first_pat, q.code)
    body = q.obj(stage_id)
    if not m or not body:
        return None
    end = q.code.find(body)
    return (m.start(), end + len(body)) if end >= 0 else None


def _seta_common(q, app, span, comp_pat, stage_id, hair_id):
    """What every stage owes the look: it stands first, it is printed with tokens, its words are plain text and
    are words the page already had, and its light moves on the theme's clock."""
    stage = q.obj(stage_id)
    ok(q.has(r"\bownStage:\s*true\b"), "%s: the page tells the shared page hero it brings its own stage" % app)
    at = q.code.find(stage) if stage else -1
    firsts = [q.code.find(t) for t in ("SetHero {", "SetCard {", "SetBanner {")]
    ok(at >= 0 and all(f < 0 or at < f for f in firsts), "%s: the stage is the first thing on the page (before the hero, the cards and the banner)" % app)
    region = q.code[span[0]:span[1]] if span else ""
    rest = (q.code[:span[0]] + q.code[span[1]:]) if span else q.code
    ok(region and not re.search(r"\"#[0-9A-Fa-f]{3,8}\"|\"transparent\"", region), "%s: the stage draws with tokens only (no colour written out)" % app)
    ok(region and not re.search(r"\b(MbPool|SetSlab|SeptPane|WidgetGlass|MbGlass|GlassMaterial)\s*\{|Theme\.mb(K\d|Onyx|Jet|GlassFace|GlassFloor)\b", region),
       "%s: the stage is printed on the window's glass (no slab, no pool, no dark fill of its own)" % app)
    texts, plains = len(re.findall(r"(?<![\w.])Text\s*\{", region)), len(re.findall(r"textFormat:\s*Text\.PlainText", region))
    ok(texts >= 3 and texts == plains, "%s: every word of the stage is plain text" % app, "%d Text, %d plain" % (texts, plains))
    crisp = len(re.findall(r"renderType:\s*Theme\.textCrisp", region))
    ok(texts == crisp, "%s: every word of the stage is set crisp" % app, "%d Text, %d crisp" % (texts, crisp))
    ok(region and not re.search(r"\bduration:\s*\d", region) and len(re.findall(r"duration:\s*Theme\.dur\w+", region)) >= 2,
       "%s: the stage's light moves on the theme's clock" % app)
    ok(region and not re.search(r"\bloops:|Animation\.Infinite|\bTimer\s*\{|running:\s*true", region), "%s: nothing in the stage animates by itself" % app)
    ok(region and not re.search(r"(?<![\w.])(?:font\.)?pixelSize:\s*\d|(?:spacing|[a-z]*Margin|margins|[a-z]*[pP]adding):\s*(?!0\b|1\b)\d", region),
       "%s: the stage's type and gaps are on the theme's scale" % app)
    new = sorted(set(s for s in re.findall(r"qsTr\((\"(?:[^\"\\]|\\.)*\")\)", region) if ("qsTr(%s)" % s) not in rest))
    # T-0252: a reader that did not answer is said on the stage, in words the page had no use for before
    new = [w for w in new if w not in ('"This system could not be read"', '"could not be read again \u00b7 as of %1"')]
    ok(region and not new, "%s: the stage says nothing the page did not already say (no new catalogue string)" % app, new)
    hair = q.obj(hair_id)
    ok(hair and "Theme.swaPlumLit" in hair and q.has(r"orientation:\s*Gradient\.Horizontal", hair)
       and len(re.findall(r"Theme\.soften\(Theme\.swaPlumLit,\s*0\)", hair)) == 2 and q.has(r"height:\s*1\b", hair),
       "%s: a plum hairline lies over the stage and fades out before the corners" % app)
    comp = q.after(comp_pat)
    ok(comp and not re.search(r"\bpage\.", comp), "%s: the stage's small part is handed what it shows (it reads nothing of the page itself)" % app)
    return stage, region, comp


def part_sound():
    q = Qml("SetPageSound.qml")
    span = _seta_region(q, r"readonly property real stageLevel\b", "levelStage")
    stage, region, pill = _seta_common(q, "Sound", span, r"\bcomponent StagePill\s*:", "levelStage", "stageHair")
    ok(q.has(r"readonly property real stageLevel:\s*page\.hasOutput\s*\?\s*Math\.max\(0,\s*Math\.min\(1,\s*Sys\.volume\)\)\s*:\s*0"),
       "Sound: the stage's level is the system's own volume (and nothing without an output)")
    setter, muter = q.after(r"\bfunction stageSet\s*\("), q.after(r"\bfunction stageMute\s*\(")
    ok(setter and q.has(r"if\s*\(page\.hasOutput\)\s*Sys\.setVolume\(", setter) and q.has(r"Math\.max\(0,\s*Math\.min\(1,\s*v\)\)", setter),
       "Sound: the stage sets the volume through Sys.setVolume, held to 0..1, only when there is an output")
    ok(muter and q.has(r"if\s*\(!page\.hasOutput\)\s*return", muter) and q.has(r"muteMark\.request\(!Sys\.muted\);\s*Sys\.toggleMute\(\)", muter),
       "Sound: the stage mutes the way the page's own mute does (the live mark, then Sys.toggleMute)")
    ok(stage and not re.search(r"Sys\.setVolume\(|Sys\.toggleMute\(|audio\.volume\s*=|audio\.muted\s*=|property real volume", stage)
       and q.count(r"Sys\.setVolume\(") == 3 and q.count(r"Sys\.toggleMute\(\)") == 4,
       "Sound: the stage keeps no level of its own and has one way in to each call (no second source of truth)",
       (q.count(r"Sys\.setVolume\("), q.count(r"Sys\.toggleMute\(\)")))
    num = q.obj("stageNumber")
    ok(num and q.has(r"text:\s*page\.hasOutput\s*\?\s*String\(Math\.round\(page\.stageLevel\s*\*\s*100\)\)\s*:\s*\"—\"", num) and "Theme.tJumbo" in num,
       "Sound: the level is set large, and is a dash (never a made-up figure) with no output")
    fig = q.obj("stageFigure")
    ok(fig and q.has(r"opacity:\s*levelStage\.live\s*\?\s*1\s*:", fig) and q.has(r"readonly property bool live:\s*page\.hasOutput\s*&&\s*!Sys\.muted", stage),
       "Sound: the figure steps back while muted or with no output")
    name = q.obj("stageName")
    ok(name and q.has(r"text:\s*page\.hasOutput\s*\?\s*Sys\.sinkLabel\(Sys\.playbackSink\)\s*:\s*qsTr\(\"No output device\"\)", name),
       "Sound: the stage names the output really in use, as the hero and the flyout do")
    lad = q.obj("stageLadder")
    ok(lad and q.has(r"readonly property int lit:\s*Math\.round\(page\.stageLevel\s*\*\s*stageLadder\.steps\)", lad)
       and q.has(r"Repeater\s*\{\s*model:\s*stageLadder\.steps", lad), "Sound: the ladder is lit up to the level, one tick per step")
    ok(lad and q.has(r"tick\.tip\s*\?\s*Theme\.swOk\s*:\s*Theme\.swText", lad) and q.has(r"!levelStage\.live\s*\?\s*Theme\.swHint", lad),
       "Sound: the last lit tick wears the accent, and the ladder dims while nothing can sound")
    ok(lad and q.has(r"Accessible\.role:\s*Accessible\.Slider", lad) and q.has(r"activeFocusOnTab:\s*page\.hasOutput", lad)
       and q.has(r"\bFocusRing\s*\{[^}]*active:\s*stageLadder\.activeFocus", lad)
       and q.has(r"Accessible\.onIncreaseAction:\s*page\.stageSet\(page\.stageLevel\s*\+\s*0\.02\)", lad)
       and q.has(r"Accessible\.onDecreaseAction:\s*page\.stageSet\(page\.stageLevel\s*-\s*0\.02\)", lad),
       "Sound: the ladder is a real slider (Tab, a focus ring, a role, up and down)")
    ok(lad and q.has(r"Qt\.Key_Right[^{]*\{\s*page\.stageSet\(page\.stageLevel\s*\+\s*0\.02\)", lad)
       and q.has(r"Qt\.Key_Left[^{]*\{\s*page\.stageSet\(page\.stageLevel\s*-\s*0\.02\)", lad)
       and q.has(r"Qt\.Key_Space[^{]*\{\s*page\.stageMute\(\)", lad), "Sound: Left / Right step the level and Space mutes, on the ladder")
    drag = q.obj("ladderDrag")
    ok(drag and q.has(r"preventStealing:\s*true", drag) and q.has(r"enabled:\s*page\.hasOutput", drag)
       and q.has(r"onPressed:[^\n]*page\.stageSet\(m\.x\s*/\s*width\)", drag)
       and q.has(r"onPositionChanged:[^\n]*ladderDrag\.pressed\)\s*page\.stageSet\(m\.x\s*/\s*width\)", drag),
       "Sound: a press or a drag along the ladder sets the level (and the page does not steal the drag)")
    ok(stage and not re.search(r"onWheel|WheelHandler", stage), "Sound: scrolling the page over the stage never changes the volume")
    key = q.obj("stageMuteKey")
    ok(key and q.has(r"Accessible\.role:\s*Accessible\.Button", key) and q.has(r"Accessible\.name:\s*Sys\.muted\s*\?\s*qsTr\(\"Unmute\"\)\s*:\s*qsTr\(\"Mute\"\)", key)
       and q.has(r"activeFocusOnTab:\s*true", key) and q.has(r"TapHandler\s*\{[^}]*onTapped:\s*page\.stageMute\(\)", key)
       and q.has(r"Qt\.Key_Space", key) and q.has(r"Qt\.Key_Return", key) and q.has(r"\bFocusRing\s*\{[^}]*active:\s*stageMuteKey\.activeFocus", key),
       "Sound: the mute key is a real button (Tab, Space / Enter, a focus ring, a name that says what it will do)")
    ok(key and q.has(r"scale:\s*muteTap\.pressed\s*\?\s*0\.9\d+\s*:\s*1", key) and q.has(r"Behavior on scale\s*\{[^}]*Theme\.durInstant", key)
       and q.has(r"opacity:\s*muteMark\.pending\s*\?", key) and q.has(r"visible:\s*page\.hasOutput", key),
       "Sound: the mute key gives under the press, shows a request in flight, and is not there without an output")
    ok(pill and q.count(r"\bStagePill\s*\{", stage) == 4, "Sound: four micro-pills stand under the ladder", q.count(r"\bStagePill\s*\{", stage))
    ok(q.has(r"word:\s*!page\.hasOutput\s*\?\s*qsTr\(\"Silent\"\)\s*:\s*Sys\.muted\s*\?\s*qsTr\(\"Muted\"\)\s*:\s*page\.stagePlaying\s*>\s*0\s*\?\s*qsTr\(\"Playing\"\)\s*:\s*qsTr\(\"Ready\"\)", stage)
       and q.has(r"readonly property int stagePlaying:\s*\(Sys\.appStreams\s*\|\|\s*\[\]\)\.length"),
       "Sound: the state pill says what the hero's chip says (Silent, Muted, Playing, Ready)")
    ok(q.has(r"visible:\s*page\.recording\.length\s*>\s*0\s*word:\s*qsTr\(\"%1 listening\"\)\.arg\(page\._apps\(page\.recording\.length\)\)\s*light:\s*Theme\.swWarn", stage),
       "Sound: an app listening to a microphone is told on the stage, in the warm light")
    ok(q.has(r"visible:\s*page\.stagePlaying\s*>\s*0\s*word:\s*page\._apps\(page\.stagePlaying\)", stage)
       and q.has(r"page\.stageLevel\s*>=\s*0\.85\s*\?\s*qsTr\(\"Loud\"\)\s*:\s*qsTr\(\"Very quiet\"\)", stage),
       "Sound: the pills count what is playing and say when it is loud or very quiet")
    # what had to stay
    ok(q.count(r"logAs:\s*\"sound_output_volume\"") == 2 and q.has(r"SetMeter\s*\{[^}]*node:\s*Sys\.audioTestMode\s*\?\s*null\s*:\s*Sys\.playbackSink"),
       "Sound: the hero's own slider and meter are untouched")
    ok(q.has(r"PwObjectTracker\s*\{\s*objects:\s*Sys\.audioTestMode\s*\?\s*\[\]"), "Sound: the node tracker is still bound (or every level reads 0)")
    keys = re.search(r"SetResetRow\s*\{[^}]*keys:\s*\[([^\]]*)\]", q.code, re.S)
    ok(keys and re.findall(r"\"(\w+)\"", keys.group(1)) == ["ui_sounds", "ui_sound_volume", "ui_sound_press", "ui_sound_notify", "ui_sound_knock",
                                                           "ui_sound_lock", "audio_app_routes", "audio_app_input_routes"],
       "Sound: the page still resets exactly the eight keys it writes")
    ok(q.count(r"(?<![\w.])Process\s*\{") == 3 and q.has(r"if\s*\(chanTest\.running\s*\|\|\s*!page\.hasOutput\)\s*return"),
       "Sound: the stage starts no process of its own (the three the page had)", q.count(r"(?<![\w.])Process\s*\{"))


def part_about():
    q = Qml("SetPageAbout.qml")
    span = _seta_region(q, r"readonly property string stageEdition\b", "identityStage")
    stage, region, plate = _seta_common(q, "About", span, r"\bcomponent IdentityFact\s*:", "identityStage", "identityHair")
    ok(q.has(r"readonly property string stageEdition:\s*page\.known\(\"edition\"\)\s*\?\s*page\.fact\(\"edition\"\)\s*:\s*qsTr\(\"Nyxus Suxyn\"\)"),
       "About: the system's name is the one /etc/os-release gave (the edition's own name until it is read)")
    ok(q.has(r"function stageFact\(k\)\s*\{\s*return page\.known\(k\)\s*\?\s*page\.fact\(k\)\s*:\s*page\.unknownText;\s*\}"),
       "About: a fact that was not read is the page's em dash, never a guess")
    ok(q.has(r"readonly property string stageRelease:\s*page\._join\(\[page\.known\(\"osversion\"\)[^\]]*page\.known\(\"arch\"\)"),
       "About: the release line is the read version and architecture")
    ok(region and not re.search(r"\"(host|statichost|product_serial|machineid_short|model|vendor)\"|currentName|renameDraft", region),
       "About: the stage repeats neither the computer's network name nor its serial or machine id")
    facts = q.obj("identityFacts")
    ok(facts and q.count(r"\bIdentityFact\s*\{", facts) == 5, "About: five fact plates stand on the stage", q.count(r"\bIdentityFact\s*\{", facts))
    for ident, label, feed in (("factBuild", "Build", r"page\.stageFact\(\"buildid\"\)"), ("factKernel", "Kernel", r"page\.stageFact\(\"kernel\"\)"),
                               ("factShell", "Shell", r"page\.shellVersion\s*!==\s*\"\"\s*\?\s*page\.shellVersion\s*:\s*page\.unknownText"),
                               ("factFirmware", "Firmware", r"page\.stageFact\(\"firmware\"\)"), ("factUptime", "Up for", r"page\.upText\s*!==\s*\"\"\s*\?\s*page\.upText\s*:\s*page\.unknownText")):
        body = q.obj(ident)
        ok(body and body in facts and q.has(r"label:\s*qsTr\(\"%s\"\);\s*value:\s*%s" % (label, feed), body),
           "About: the %s plate shows the fact the collector read" % label)
        ok(body and q.has(r"canCopy:\s*page\.stageCanCopy\s*&&\s*%s\.value\s*!==\s*page\.unknownText" % ident, body)
           and q.has(r"onCopyWanted:\s*page\.stageCopy\(%s\.value\)" % ident, body),
           "About: the %s plate copies its own value, and only when there is one" % label)
    ok(q.has(r"readonly property bool stageCanCopy:\s*page\.collected\s*&&\s*page\.facts\[\"hasWlcopy\"\]\s*===\s*\"yes\""),
       "About: a plate can copy only once the system is read and the clipboard tool was found")
    copy = q.after(r"\bfunction stageCopy\s*\(")
    ok(copy and q.has(r"!page\.stageCanCopy\s*\|\|\s*copyProc\.running\s*\|\|\s*String\(v\)\s*===\s*page\.unknownText\)\s*return", copy)
       and q.has(r"copyProc\.command\s*=\s*\[\"wl-copy\",\s*\"--\",\s*String\(v\)\];\s*copyProc\.running\s*=\s*true", copy),
       "About: a plate copies through the page's one copy process (argv, never a shell)")
    ok(q.count(r"(?<![\w.])Process\s*\{") == 6 and not re.search(r"(?<![\w.])Process\s*\{", region) and q.count(r"\bid:\s*copyProc\b") == 1, "About: the stage starts no process of its own (the six the page has; T-0252's parts list is the page's)",
       q.count(r"(?<![\w.])Process\s*\{"))
    ok(plate and q.has(r"Accessible\.role:\s*fc\.canCopy\s*\?\s*Accessible\.Button\s*:\s*Accessible\.StaticText", plate)
       and q.has(r"activeFocusOnTab:\s*fc\.canCopy", plate) and q.has(r"\bFocusRing\s*\{[^}]*active:\s*fc\.activeFocus", plate)
       and q.has(r"Qt\.Key_Space", plate) and q.has(r"TapHandler\s*\{[^}]*enabled:\s*fc\.canCopy;\s*onTapped:\s*fc\.copyWanted\(\)", plate),
       "About: a plate is a button only while it can do something (Tab, Space / Enter, a focus ring)")
    ok(plate and q.has(r"readonly property bool lit:\s*fc\.canCopy\s*&&\s*\(fcHov\.hovered\s*\|\|\s*fc\.activeFocus\)", plate)
       and q.count(r"\bfc\.lit\b", plate) >= 2 and q.has(r"scale:\s*fc\.canCopy\s*&&\s*fcTap\.pressed\s*\?\s*0\.9\d+\s*:\s*1", plate)
       and q.has(r"Behavior on scale\s*\{[^}]*Theme\.durInstant", plate),
       "About: a plate lights under the pointer and the focus, and gives under the press")
    crest = q.obj("identityCrest")
    # T-0185, changed: the crest had to stand on Theme.sbPlum. That is the bar's plum; the owner, 2026-12-24: "no purple
    # anywhere". It stands on the pool every app's chosen thing stands on (the glass's tone in the black look).
    ok(crest and "Theme.calTodayPool" in crest and "Theme.sbPlum" not in crest and q.has(r"text:\s*page\.stageEdition\.charAt\(0\)\.toUpperCase\(\)", crest)
       and q.has(r"font\.family:\s*page\.wordmarkFont", crest), "About: the crest is the system's initial, in the wordmark face, on the pool")
    ok(crest and q.obj("crestBeat") and q.has(r"function onStampedAtChanged\(\)\s*\{\s*if\s*\(page\.stampedAt\s*!==\s*\"\"\s*&&\s*!Theme\.stillMotion\)\s*crestBeat\.restart\(\)", crest),
       "About: the crest beats once each time the system is read (and not at all under Reduce motion)")
    name = q.obj("identityName")
    ok(name and q.has(r"text:\s*page\.stageEdition\.toUpperCase\(\)", name) and q.has(r"font\.family:\s*page\.wordmarkFont", name)
       and q.has(r"Accessible\.role:\s*Accessible\.Heading", name), "About: the system's name is set in the wordmark face, as a heading")
    stamp = q.obj("identityStamp")
    ok(stamp and q.has(r"page\.copyNote\s*!==\s*\"\"\s*\?\s*page\.copyNote", stamp)
       and q.has(r"page\.stampedAt\s*===\s*\"\"\s*\?\s*qsTr\(\"Reading…\"\)\s*:\s*qsTr\(\"as of %1\"\)\.arg\(page\.stampedAt\)", stamp),
       "About: the stage says when the system was read (or that it is being read) and what a copy did")
    ok(q.has(r"opacity:\s*page\.collected\s*\?\s*1\s*:", q.obj("identityHair")), "About: the hairline is quiet until the system has answered")
    # what had to stay
    ok(q.has(r"\[\"Hostname\",\s*\"host\"\]") and q.count(r"copyProc\.command\s*=\s*\[\"wl-copy\",\s*\"--\",\s*(?:page|pg)\.reportText\(\)\]") == 2,
       "About: the copied report is the same report (both of its buttons)")
    ok(q.has(r"\"timeout\",\s*\"-k\",\s*\"5\",\s*\"60\",\s*\"hostnamectl\",\s*\"set-hostname\",\s*page\.renameWanted")
       and "^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$" in q.src, "About: the rename is still bounded and its name rule unchanged")
    ok("umask 077" in q.src and "[mac]" in q.src and "(password|passwd|passphrase|psk|token|secret|api[_-]?key)" in q.src,
       "About: the diagnostics export still masks addresses and secrets and writes a private file")
    ok(q.has(r"onReshown:\s*page\.readAll\(\)") and q.has(r"function readAll\(\)\s*\{\s*collector\.running\s*=\s*true;\s*scrProbe\.running\s*=\s*true;"), "About: the page still reads the system again each time it is shown")


def part_appearance():
    q = Qml("SetPageAppearance.qml")
    span = _seta_region(q, r"readonly property var accentNames\b", "previewStage")
    stage, region, chip = _seta_common(q, "Appearance", span, r"\bcomponent LookChip\s*:", "previewStage", "previewHair")
    reset = re.search(r"SetResetRow\s*\{[^}]*keys:\s*\[([^\]]*)\]", q.code, re.S)
    reset_keys = re.findall(r"\"(\w+)\"", reset.group(1)) if reset else []
    # the chips: each writes the key its row writes, through the same writer
    chips = q.obj("stageChips")
    ok(chips and q.count(r"\bLookChip\s*\{", chips) == 4, "Appearance: four choice chips stand beside the preview", q.count(r"\bLookChip\s*\{", chips))
    acc, nxt = q.obj("chipAccent"), q.after(r"\bfunction stageNextAccent\s*\(")
    row = q.around(r"key:\s*\"accent_tone\"")
    offered = re.findall(r"\{\s*value:\s*\"(\w+)\"", row)
    order = re.search(r"var order\s*=\s*\[([^\]]*)\]", nxt or "")
    ok(acc and q.has(r"onTapped:\s*page\.stageNextAccent\(\)", acc) and q.has(r"light:\s*Theme\.lmLive", acc) and q.has(r"dot:\s*true", acc)
       and q.has(r"visible:\s*Theme\.mxBleed\s*&&\s*Prefs\.lightMeaning", acc),
       "Appearance: the accent chip shows the live accent, and is there only while the accent row can be used")
    ok(order and offered and re.findall(r"\"(\w+)\"", order.group(1)) == offered
       and q.has(r"SettingsStore\.setValue\(\"accent_tone\",\s*order\[\(order\.indexOf\(Prefs\.accentTone\)\s*\+\s*1\)\s*%\s*order\.length\]\)", nxt),
       "Appearance: the accent chip steps through exactly the accents its row offers, in the same key", (order and order.group(1), offered))
    ok(q.has(r"value:\s*page\.accentNames\[page\.stageAccent\]", acc) and all(q.has(r"%s:\s*qsTr\(\"%s\"\)" % kv) for kv in
                                                                               (("white", "WHITE"), ("wine", "WINE"))),
       "Appearance: the accent chip names the accent with the row's own words")
    ok(not q.obj("chipMark") and not q.obj("markChoice") and "mark_theme" not in q.code and "markTheme" not in q.code and "applyTheme" not in q.code,
       "Appearance: there is one mark, so nothing on the page offers, reads or writes another (T-0207)")
    corners = q.obj("chipCorners")
    ok(corners and q.has(r"onTapped:\s*SettingsStore\.setValue\(\"panel_chamfer\",\s*page\.panelChamfer\s*>\s*0\s*\?\s*0\s*:\s*18\)", corners)
       and q.has(r"SettingsStore\.setValue\(\"panel_chamfer\",\s*18\);") and q.has(r"SettingsStore\.setValue\(\"panel_chamfer\",\s*0\);"),
       "Appearance: the corners chip writes the two values its row writes (0 and 18)")
    bar = q.obj("chipBar")
    ok(bar and q.has(r"onTapped:\s*SettingsStore\.setValue\(\"swirl_enabled\",\s*!page\.paintOn\)", bar)
       and q.has(r"value:\s*page\.paintOn\s*\?\s*qsTr\(\"Swirls\"\)\s*:\s*qsTr\(\"Still\"\)", bar),
       "Appearance: the bar chip turns the living paint on and off, as its switch does")
    sky = q.obj("chipSky")
    ok(sky and q.has(r"onTapped:\s*Bus\.openSettings\(\"wallpaper\"\)", sky) and "sky_mode" not in (stage or "x sky_mode") and "look_set" not in (stage or "x look_set"),
       "Appearance: the sky chip opens Wallpaper (the stage writes neither the sky nor the look)")
    wrote = set(re.findall(r"SettingsStore\.setValue\(\"(\w+)\"", region))
    ok(wrote == {"accent_tone", "panel_chamfer", "swirl_enabled"} and wrote <= set(reset_keys),
       "Appearance: every key a chip writes is one the page's Reset puts back", sorted(wrote - set(reset_keys)))
    ok(q.has(r"readonly property string stageSky:\s*page\.sky\s*===\s*\"headliner\"\s*\?\s*qsTr\(\"Starlight\"\)\s*:\s*page\.sky\s*===\s*\"layered\"\s*\?\s*qsTr\(\"Layers\"\)\s*:\s*qsTr\(\"Picture\"\)")
       and Qml("SetPageWallpaper.qml").has(r"\{\s*value:\s*\"layered\",\s*label:\s*qsTr\(\"Layers\"\)\s*\}"),   # the choice itself is on Wallpaper since T-0125
       "Appearance: the stage reads the sky by the values the sky choice writes")
    ok(chip and q.has(r"Accessible\.role:\s*Accessible\.Button", chip) and q.has(r"activeFocusOnTab:\s*true", chip)
       and q.has(r"\bFocusRing\s*\{[^}]*active:\s*lc\.activeFocus", chip) and q.has(r"Qt\.Key_Space", chip) and q.has(r"Qt\.Key_Return", chip)
       and q.has(r"Accessible\.name:\s*lc\.label\s*\+\s*\" \"\s*\+\s*lc\.value", chip),
       "Appearance: a chip is a real button (Tab, Space / Enter, a focus ring, a name with its value)")
    ok(chip and q.has(r"scale:\s*lcTap\.pressed\s*\?\s*0\.9\d+\s*:\s*1", chip) and q.has(r"Behavior on scale\s*\{[^}]*Theme\.durInstant", chip)
       and q.count(r"\blc\.lit\b", chip) >= 2, "Appearance: a chip lights under the pointer and the focus, and gives under the press")
    # the preview: every part is fed by a live token or one of the page's own readings
    panel = q.obj("previewPanel")
    ok(panel and q.has(r"Rectangle\s*\{\s*visible:\s*page\.panelChamfer\s*<=\s*0", panel)
       and q.has(r"visible:\s*page\.panelChamfer\s*>\s*0", q.obj("previewCut")) and q.has(r"readonly property real c:\s*Theme\.instChamfer", q.obj("previewCut"))
       and q.count(r"\bPathLine\s*\{", q.obj("previewCut")) == 6 and q.obj("previewCut") in panel and q.has(r"^import QtQuick\.Shapes\s*$", q.src.replace("\r", "")) is not None
       and re.search(r"(?m)^import QtQuick\.Shapes\s*$", q.src) is not None and "SetEtch" not in panel,
       "Appearance: the preview's panel is rounded or cut, as Panel corners says")
    sw, lights = q.obj("previewSwitch"), q.obj("previewLights")
    ok(sw and q.count(r"Theme\.swOk\b", sw) >= 3, "Appearance: the preview's switch wears the live accent")
    ok(lights and [t for t in re.findall(r"color:\s*Theme\.(\w+)", lights)] == ["swOk", "swWarn", "swDanger"],
       "Appearance: the preview shows the three status lights as they are now (on, hot, wrong)")
    pmark = q.obj("previewMark")
    ok(pmark and q.has(r"radius:\s*width\s*/\s*2", pmark) and "rotation" not in pmark, "Appearance: the preview's mark is the medallion")
    pbar = q.obj("previewBar")
    ok(pbar and q.has(r"model:\s*page\.paintOn\s*\?\s*22\s*:\s*0", pbar) and q.has(r"visible:\s*!page\.paintOn", pbar),
       "Appearance: the preview's bar carries paint only while Living paint is on, and a still line when it is off")
    ok(pbar and q.has(r"page\.stageShadow\s*\?", pbar) and q.has(r"page\.paintStrength", pbar) and q.has(r"page\.musicOn\s*&&\s*page\.spectrumOn", pbar)
       and q.has(r"readonly property bool stageShadow:\s*page\.swirlMode\.indexOf\(\"shadow\"\)\s*===\s*0"),
       "Appearance: the paint in the preview follows the filament mode, the paint strength and the music visualiser")
    prev = q.obj("lookPreview")
    ok(prev and q.has(r"model:\s*page\.sky\s*===\s*\"headliner\"\s*\?\s*18\s*:\s*0", prev) and q.has(r"model:\s*page\.sky\s*===\s*\"layered\"\s*\?\s*3\s*:\s*0", prev)
       and q.has(r"visible:\s*page\.sky\s*!==\s*\"headliner\"\s*&&\s*page\.sky\s*!==\s*\"layered\"", q.obj("previewPicture")) and q.obj("previewPicture") in prev and "Theme.sbPlum" in q.obj("previewSky"),
       "Appearance: the preview's sky is Starlight, Layers or a picture, as Sky says, on the velvet plum")
    ok(prev and all(b and b in prev for b in (panel, pbar, q.obj("previewSky"))) and q.has(r"Accessible\.role:\s*Accessible\.Graphic", prev),
       "Appearance: the sky, the panel and the bar are one small desktop")
    lookname = q.obj("stageLookName")
    ok(lookname and q.has(r"Theme\.mxBleed\s*\?\s*qsTr\(\"Black from the glass\"\)", lookname) and q.has(r"page\.lookSet\s*===\s*\"magma\"", lookname),
       "Appearance: the stage names the look that is on (read from the one place the shell reads it)")
    # what had to stay
    ok(q.has(r"readonly property bool lyricsOn:\s*SettingsStore\.boolValue\(\"lyrics_online\",\s*false\)")
       and q.has(r"checked:\s*page\.lyricsHelper\s*===\s*1\s*&&\s*page\.lyricsOn") and q.has(r"available:\s*page\.lyricsHelper\s*===\s*1"),
       "Appearance: synced lyrics still default to off and can only be turned on once the helper is found (the consent gate)")
    ok(q.has(r"onCleared:\s*\{\s*soundTheme\.command\s*=\s*\[\"env\",\s*page\.execPath,\s*\"nyxus-sound\",\s*\"set-theme\",\s*\"nyxus\"\];\s*soundTheme\.running\s*=\s*true"),
       "Appearance: the page's Reset still puts the NYXUS sounds back")
    ok(len(reset_keys) == 24 and len(set(reset_keys)) == 24 and q.has(r"readonly property string lookSet:\s*Prefs\.lookSet\s*===\s*\"magma\"\s*\?\s*\"magma\"\s*:\s*\"ice\""),
       "Appearance: the page still resets its 24 keys and reads the look from Prefs", len(reset_keys))
    ok(q.has(r"Component\.onCompleted:\s*\{\s*lyricsProbe\.running\s*=\s*true;\s*page\.writeGhosttyLook\(") and q.count(r"(?<![\w.])Process\s*\{") == 4,
       "Appearance: the stage starts no process of its own (the four the page had)", q.count(r"(?<![\w.])Process\s*\{"))


# ── 4. the centerpieces: setb ─────────────────────────────────────────────────────────────
# T-0109 test part "setb": the Network posture stage and the Wallpaper spotlight stage.
# Uses only the injected names ok, Qml, read, re, os, ROOT.

def _prop(q, name):
    """The right-hand side of a root `readonly property <type> name: ...` up to the next declaration."""
    m = re.search(r"readonly property \w+ %s\s*:(.*?)(?=\n    (?:readonly property|property|function|[A-Z]\w*\s*\{))" % re.escape(name),
                  q.code, re.S)
    return m.group(1) if m else ""


def _texts_plain(q, body):
    """(how many Text objects the body opens, how many of them say PlainText themselves)."""
    n = plain = 0
    for m in re.finditer(r"(?<![\w.])Text\s*\{", body):
        depth, i = 0, m.end() - 1
        while i < len(body):
            if body[i] == "{":
                depth += 1
            elif body[i] == "}":
                depth -= 1
                if depth == 0:
                    break
            i += 1
        n += 1
        if re.search(r"textFormat:\s*Text\.PlainText", body[m.end():i]):
            plain += 1
    return n, plain


def _reused(q, region):
    """qsTr strings of the region that stand nowhere else in the file (a new catalogue string)."""
    new = []
    for s in sorted(set(re.findall(r"qsTr\(\"((?:[^\"\\]|\\.)*)\"\)", region))):
        if q.code.count('qsTr("%s")' % s) <= region.count('qsTr("%s")' % s):
            new.append(s)
    return new


def part_network():
    q = Qml("SetPageNetwork.qml")
    stage = q.obj("netPosture")
    ok(stage, "Network: the posture stage is there (netPosture)")
    ok(q.has(r"\bSetPage\s*\{\s*id:\s*page\b") and q.has(r"\n    ownStage:\s*true\b"),
       "Network: the page says it opens on a stage of its own (ownStage)")
    at = q.code.find(stage) if stage else -1
    firsts = [m.start() for m in re.finditer(r"\n    (?:SetCard|SetInstWifi|SetResetRow)\s*\{|sourceComponent:\s*SetHero\s*\{", q.code)]
    ok(at >= 0 and firsts and at < min(firsts), "Network: the stage stands over the hero and every card of the page")

    # the posture, read from what the page already holds
    up, online, stranded = _prop(q, "postureUp"), _prop(q, "postureOnline"), _prop(q, "postureStranded")
    ok("page.wifiJoined" in up and "page.onWire" in up, "Network: 'up' is Wi-Fi joined or a cable, the hero's own test")
    ok(all(t in online for t in ("page.postureUp", "!page.routeless", "!page.portal", "page.connectivityState")),
       "Network: 'online' needs a route, no sign-in wall and a passed check")
    known = _prop(q, "detKnown")       # T-0242: read, and read well: a read that failed raises no alert either
    ok("page.detKnown" in stranded and "page.detRead" in known and "!page.postureOnline" in stranded and "!page.portal" in stranded,
       "Network: the alert waits for the read of the route (never raised on a page that has not read yet)")
    air = _prop(q, "postureOpenAir")
    ok("!page.onWire" in air and q.has(r"Sys\.wifiIsOpen\(wifiInst\.current\)", air),
       "Network: an open network is told by the scan's own answer for the joined one, on Wi-Fi only")
    vpn = q.after(r"readonly property var postureVpn\s*:")
    ok(vpn and q.has(r"page\.vpnRows\[i\]\.on", vpn) and "return null" in vpn, "Network: the VPN in use is the one the VPN list marks on")
    met = q.after(r"readonly property string postureMetered\s*:")
    ok(met and q.has(r"page\.editUuid\s*!==\s*live", met) and q.has(r"page\.det\.uuid", met) and q.has(r"page\.editCur\.metered", met)
       and not q.has(r"page\.metered\b", met),
       "Network: 'metered' is what NetworkManager has stored for the connection carrying the traffic (not the unsaved choice)")
    light = _prop(q, "postureLight")
    order = [light.find(t) for t in ("Theme.swaDangerMi", "Theme.swaWarnMi", "Theme.swaOkMi")]
    ok(all(p >= 0 for p in order) and order == sorted(order) and q.has(r"page\.postureStranded\s*\?\s*Theme\.swaDangerMi", light),
       "Network: the posture light runs alert, warm, cool on the look's own status lights", order)
    ok(q.has(r"page\.postureOpenAir\s*&&\s*page\.postureVpn\s*===\s*null", light) and "page.portal" in light,
       "Network: a sign-in wall, or an open network with no VPN over it, is the warm light")
    word = _prop(q, "postureWord")
    words = ("Sign in needed", "Online", "No internet", "Connected", "Offline")
    ok(all('qsTr("%s")' % w in word for w in words), "Network: the verdict is one of the hero's five words")
    name = _prop(q, "postureName")
    ok("Sys.wifiName" in name and "page.det.name" in name and 'qsTr("Airplane mode")' in name,
       "Network: the stage is named after what carries the traffic (the cable's profile, the Wi-Fi network, airplane mode)")
    pills = q.after(r"readonly property var posturePills\s*:")
    for lab, feed in (("Signal", "wifiInst.qual"), ("VPN", "page.postureVpn"), ("Metered connection", "page.postureMetered"),
                      ("Proxy", "page.proxyMode"), ("Hotspot", "page.hotspotOn"), ("Airplane mode", "NetWatch.airplaneOn"),
                      ("Wired", "page.heroRate")):
        ok('qsTr("%s")' % lab in pills and feed in pills, "Network: the %s pill is fed by %s" % (lab, feed))
    ok(q.has(r"page\.postureOpenAir\s*\?\s*qsTr\(\"Open\"\)\s*:\s*qsTr\(\"Secured\"\)", pills), "Network: the lock pill says Open or Secured")
    ok(q.has(r"if\s*\(page\.postureMetered\s*!==\s*\"\"\)", pills) and q.has(r"page\.vpnRead\s*&&\s*page\.vpnTool", pills),
       "Network: a pill whose fact is not known is not shown (metered, VPN)")

    # the stage itself
    ok(q.has(r"Repeater\s*\{\s*model:\s*page\.posturePills", stage), "Network: the pills are drawn from the page's list")
    ok(q.count(r"page\.postureLight\b", stage) >= 5 and q.obj("postureLamp") in stage and q.obj("postureHalo") in stage
       and "page.postureLight" in q.obj("postureRule"),
       "Network: the lamp, its halo and the light along the top all wear the posture's colour")
    ok(q.has(r"text:\s*page\.postureName\b", stage) and q.has(r"text:\s*page\.postureWord\b", stage),
       "Network: the stage prints the name and the verdict")
    ok(q.has(r"activeFocusOnTab:\s*true", stage) and q.has(r"Accessible\.role:\s*Accessible\.Button", stage)
       and q.has(r"Accessible\.name:\s*page\.postureName\s*\+[^\n]*page\.postureWord", stage) and q.has(r"\bFocusRing\s*\{[^}]*netPosture\.activeFocus", stage),
       "Network: the stage is a real control (Tab, a role, a spoken name, a focus ring)")
    ok(q.count(r"page\.refreshNet\(true\)", stage) == 3 and q.has(r"Qt\.Key_Space", stage) and q.has(r"TapHandler\s*\{[^}]*page\.refreshNet\(true\)", stage)
       and q.has(r"Accessible\.onPressAction:\s*page\.refreshNet\(true\)", stage),
       "Network: a tap, Space / Enter and the press action all read the network again through page.refreshNet()")
    fn = q.after(r"\bfunction refreshNet\s*\(")
    ok(all(t in fn for t in ("vpnProbe.fresh();", "page.readTailscale();", "detailsProc.running = true", "connList.running = true"))
       and q.has(r"function fresh\(\)\s*\{\s*if \(vpnProbe\.running\) vpnProbe\.again = true; else vpnProbe\.running = true;\s*\}"),
       "Network: refreshNet is the page's one re-read (VPN list, Tailscale, route details, saved connections)")
    ok(q.has(r"scale:\s*postureTap\.pressed\s*\?\s*0\.9\d+\s*:\s*1", stage) and q.has(r"Behavior on scale\s*\{[^}]*Theme\.durInstant", stage),
       "Network: the stage gives under the press, on the theme's clock")
    ok(q.has(r"readonly property bool lit\s*:\s*postureHov\.hovered\s*\|\|\s*netPosture\.activeFocus", stage) and q.count(r"netPosture\.lit\b", stage) >= 5,
       "Network: hover and keyboard focus light the stage (ground, rule, halo, verdict, pills)")
    ok(q.has(r"function onPostureWordChanged\(\)\s*\{\s*postureBeat\.restart\(\)", stage) and q.obj("postureBeat")
       and not q.has(r"Animation\.Infinite|loops\s*:", stage),
       "Network: the halo beats once when the verdict changes, and nothing loops")
    ok(q.has(r"MbPool\s*\{[^}]*kind:\s*\"tile\"", stage) and not q.has(r"\bplain\s*:", stage) and q.count(r"\bMbPool\s*\{", stage) == 1,
       "Network: the ground is the kit's own tile pool (printed on the one glass), one of it")
    n, plain = _texts_plain(q, stage)
    ok(n >= 5 and n == plain, "Network: every word on the stage is printed as plain text (a network or VPN name is an outside string)", (n, plain))
    region = stage + up + online + stranded + air + vpn + met + light + word + name + pills
    ok(stage and not re.search(r"\"#[0-9A-Fa-f]{3,8}\"", region) and not re.search(r"Theme\.mb(K\d|Onyx|Jet|Glass)", region),
       "Network: the stage draws with tokens only (no colour written out, no dark fill of its own)")
    durs = re.findall(r"duration:\s*([^;}\n]+)", stage)
    ok(durs and all(d.strip().startswith("Theme.dur") for d in durs), "Network: every motion on the stage runs on the theme's clock", durs)
    ok(stage and not re.search(r"\b(Process|Timer|SettingsStore|XMLHttpRequest)\b", region), "Network: the stage starts nothing and stores nothing of its own")
    ok(stage and not _reused(q, region), "Network: the stage adds no string the page did not already hold", _reused(q, region))

    # what had to stay as it was
    ok(q.has(r"cmd\s*=\s*cmd\.concat\(\[\"connection\.metered\",\s*page\.metered\]\)") and q.has(r"id:\s*drvMetered\b")
       and q.has(r"\{\s*value:\s*\"unknown\",\s*label:\s*qsTr\(\"Automatic\"\)\s*\}"),
       "Network: the metered control still writes connection.metered through Apply, with its three answers")
    ok(q.has(r"vpnAct\.command\s*=\s*\[\"env\",\s*page\.execPath,\s*\"nyxus-vpn\",\s*vrow\.modelData\.on\s*\?\s*\"--down\"\s*:\s*\"--up\""),
       "Network: a VPN is still switched by nyxus-vpn on the shipped-first PATH")
    ok(q.count(r"stdinEnabled:\s*true") >= 4 and q.has(r"eapJoin\.write\(page\._eapPayload\);\s*page\._eapPayload\s*=\s*\"\"")
       and q.has(r"joiner\.write\(page\.joinPass"),
       "Network: passwords still go in on stdin and the Enterprise payload is wiped as soon as it is written")
    ok(q.has(r"sourceComponent:\s*SetHero\s*\{\s*id:\s*netHero\b") and q.has(r"\bSetNetPath\s*\{\s*id:\s*wayOut\b"),
       "Network: the hero and the way-out card are still there under the stage")


def part_wallpaper():
    q = Qml("SetPageWallpaper.qml")
    stage = q.obj("wallSpot")
    ok(stage, "Wallpaper: the spotlight stage is there (wallSpot)")
    ok(q.has(r"\bSetPage\s*\{\s*id:\s*page\b") and q.has(r"\n    ownStage:\s*true\b"),
       "Wallpaper: the page says it opens on a stage of its own (ownStage)")
    at = q.code.find(stage) if stage else -1
    firsts = [m.start() for m in re.finditer(r"\n    (?:SetCard|SetResetRow)\s*\{|sourceComponent:\s*SetHero\s*\{|sourceComponent:\s*SetCard\s*\{", q.code)]
    ok(at >= 0 and firsts and at < min(firsts), "Wallpaper: the stage stands over the hero and every card of the page")

    frame, img = q.obj("spotFrame"), q.obj("spotImg")
    ok(img and q.has(r"source:\s*page\.shownPath\s*!==\s*\"\"\s*\?\s*\"file://\"\s*\+\s*page\.shownPath", img) and img in frame,
       "Wallpaper: the spotlight shows the picture on the desktop, or the one being tried out (page.shownPath)")
    ok(q.has(r"fillMode:\s*Image\.PreserveAspectCrop", img) and q.has(r"asynchronous:\s*true", img)
       and q.has(r"sourceSize\.width:\s*1920\b", img) and q.has(r"sourceSize\.height:\s*1080\b", img),
       "Wallpaper: the picture is loaded off the main thread, sharp to a full-HD width, and never larger than that in memory")
    ok(q.has(r"page\.liveOn\s*&&\s*!page\.previewing\s*\?\s*0\.\d+\s*:\s*1", img),
       "Wallpaper: under the live sky the still is held back (it is not what the desktop shows on top)")
    ok(q.has(r"width:\s*parent\.width", frame) and q.has(r"height:\s*Math\.round\(Math\.max\(\d+,\s*Math\.min\(\d+,\s*width\s*\*\s*0\.\d+\)\)\)", frame),
       "Wallpaper: the frame takes the whole column and keeps a cinema shape between two limits")
    ok(q.has(r"\n\s*clip:\s*true", frame) and not re.search(r"(?<![\w.])radius\s*:\s*Theme\.r\d", stage),
       "Wallpaper: the picture is cut by a square frame (no rounded clip, no second curve at a corner)")
    ok(q.has(r"qsTr\(\"No picture set\"\)", frame) and q.has(r"qsTr\(\"This picture cannot be opened\"\)", frame)
       and q.has(r"spotImg\.status\s*===\s*Image\.Error", frame),
       "Wallpaper: no picture and a picture that will not open each have their own words")
    label = q.obj("spotLabel")
    ok(label and "Theme.wineLine : Theme.plum" in label and q.has(r"text:\s*wallSpot\.name\s*!==\s*\"\"\s*\?\s*wallSpot\.name\s*:\s*page\.liveOn\s*&&\s*!page\.previewing\s*\?\s*qsTr\(\"Starlight\"\)\s*:\s*qsTr\(\"No wallpaper\"\)", label)
       and q.has(r"readonly property string name:\s*page\.labelFor\(page\.shownPath\)", stage),
       "Wallpaper: the museum label names the picture under a short rule in the look's own line")
    ok(q.has(r"page\.liveOn\s*&&\s*!page\.previewing\s*\?\s*\(wallSpot\.name\s*!==\s*\"\"\s*\?\s*qsTr\(\"Starlight\"\)\s*:\s*qsTr\(\"The live sky\"\)\)\s*:[^\n]*page\.sourceLabel\(page\.shownPath\)", label),
       "Wallpaper: the label says where the picture comes from (Yours, Included, System), or Starlight while the sky is live")
    state = q.obj("spotState")
    ok(state and q.count(r"\bSetChip\s*\{", state) == 3, "Wallpaper: three state chips stand on the picture", q.count(r"\bSetChip\s*\{", state))
    ok(q.has(r"text:\s*page\.previewing\s*\?\s*qsTr\(\"Not set yet\"\)\s*:\s*qsTr\(\"On your desktop\"\)", state)
       and q.has(r"tone:\s*page\.previewing\s*\?\s*\"warn\"\s*:\s*\"ok\"", state),
       "Wallpaper: a chip says whether the picture is on the desktop or only tried out")
    ok(q.has(r"qsTr\(\"%1 of %2\"\)\.arg\(page\.spotAt\s*\+\s*1\)\.arg\(page\.shown\.length\)", state)
       and q.has(r"visible:\s*page\.spotAt\s*>=\s*0", state),
       "Wallpaper: a chip gives the picture's place in the list (hidden when a filter hides the picture)")
    ok(q.has(r"visible:\s*page\.cycleOn", state) and q.has(r"page\.intervalText\(page\.cycleSecs\)", state),
       "Wallpaper: a chip shows the slideshow and its pace while it runs")

    # stepping and the picks: previews only, the same state a tile sets
    at_ = q.after(r"readonly property int spotAt\s*:")
    ok(at_ and q.has(r"page\.shown\[i\]\.path\s*===\s*page\.shownPath", at_) and "return -1" in at_,
       "Wallpaper: the stage knows which picture of the list is in the light")
    step = q.after(r"\bfunction spotStep\s*\(")
    ok(step and q.has(r"page\.previewPath\s*=\s*page\.shown\[", step) and "applyPath" not in step and q.has(r"if\s*\(n\s*===\s*0\)\s*return", step),
       "Wallpaper: a step along the list is a preview (never a set), and does nothing in an empty list")
    ok(q.has(r"Keys\.onLeftPressed:\s*page\.spotStep\(-1\)", stage) and q.has(r"Keys\.onRightPressed:\s*page\.spotStep\(1\)", stage),
       "Wallpaper: Left and Right step through the pictures")
    ok(q.has(r"Repeater\s*\{\s*model:\s*\[-1,\s*1\]", frame) and q.has(r"page\.spotStep\(spotArrow\.modelData\)", frame)
       and q.has(r"opacity:\s*wallSpot\.lit\s*\?\s*1\s*:\s*0", frame),
       "Wallpaper: the two arrows on the picture step the same way, and show only under the hand or the keys")
    picks = q.after(r"readonly property var spotPicks\s*:")
    # T-0252 (the owner, 25 Dec: "says 17 images but only 4 are showing"): the row holds every picture, the desktop's own first
    ok(picks and not re.search(r"out\.length\s*<", picks) and q.has(r"\(Math\.max\(home,\s*0\)\s*\+\s*k\)\s*%\s*n", picks)
       and q.has(r"page\.shown\[i\]\.path\s*===\s*page\.currentPath", picks) and "shownPath" not in picks and "previewPath" not in picks,
       "Wallpaper: the picks are all the pictures, the desktop's own first, and stand still while one is tried out")
    strip = q.obj("spotStrip")
    pick = q.obj("pick")
    ok(strip and pick and pick in strip and q.has(r"\bListView\s*\{[^{}]*model:\s*page\.spotPicks", strip),
       "Wallpaper: the row under the picture is drawn from the picks")
    ok(q.has(r"activeFocusOnTab:\s*true", pick) and q.has(r"Accessible\.role:\s*Accessible\.Button", pick)
       and q.has(r"Accessible\.name:\s*pick\.modelData\.label", pick) and q.has(r"Qt\.Key_Space", pick)
       and q.has(r"pick\.activeFocus\s*\?\s*page\.spotFocusInk", pick),
       "Wallpaper: a pick is a real control (Tab, a role, its name, Space / Enter, the page's focus ink)")
    ok(q.has(r"onTapped:\s*page\.previewPath\s*=\s*pick\.modelData\.path", pick) and q.has(r"onDoubleTapped:\s*page\.applyPath\(pick\.modelData\.path\)", pick)
       and q.count(r"page\.previewPath\s*=\s*pick\.modelData\.path", pick) == 3,
       "Wallpaper: a pick previews on a tap or a key and sets on a double-click, as a tile of the grid does")
    ok(q.has(r"readonly property bool lit\s*:\s*pickHov\.hovered\s*\|\|\s*pick\.activeFocus", pick) and q.count(r"\bpick\.lit\b", pick) >= 2
       and q.has(r"scale:\s*pickTap\.pressed\s*\?\s*0\.9\d+\s*:\s*1", pick),
       "Wallpaper: a pick lights under the hand and gives under the press")

    # setting: one door
    calls = re.findall(r"page\.applyPath\(([^)]*)\)", stage)
    ok(len(calls) == 5 and set(calls) == {"page.previewPath", "pick.modelData.path"},
       "Wallpaper: everything on the stage that sets a wallpaper goes through page.applyPath()", calls)
    ok(q.count(r"if\s*\(page\.previewing\)\s*page\.applyPath\(page\.previewPath\)", stage) == 2
       and q.has(r"if\s*\(page\.previewing\s*&&\s*!spotFrame\.overArrow\(pt\.position\)\)\s*page\.applyPath\(page\.previewPath\)", frame),
       "Wallpaper: Enter, the press action and a double-click on the picture set it only while it is a preview")
    over = q.after(r"\bfunction overArrow\s*\(")
    ok(over and "page.shown.length > 1" in over and q.has(r"p\.x\s*<=", over) and q.has(r"p\.x\s*>=", over)
       and q.has(r"gesturePolicy:\s*TapHandler\.ReleaseWithinBounds", q.obj("arrowTap")),
       "Wallpaper: two quick taps on an arrow are two steps, never 'set this one'")
    ok(q.has(r"readonly property bool isPreview\s*:\s*page\.previewing\s*&&\s*page\.previewPath\s*===\s*pick\.modelData\.path", pick)
       and q.has(r"pick\.isPreview\s*\?\s*page\.copper", pick),
       "Wallpaper: the pick being tried out wears the page's 'only a preview' mark")
    ok(q.has(r"ev\.key\s*===\s*Qt\.Key_Escape\s*&&\s*page\.previewing\)\s*\{\s*page\.previewPath\s*=\s*\"\"", stage),
       "Wallpaper: Escape puts a preview back (and is left alone when there is none)")
    ok(q.has(r"SetButton\s*\{[^}]*qsTr\(\"Set wallpaper\"\)[^}]*busy:\s*applyProc\.running[^}]*onClicked:\s*page\.applyPath\(page\.previewPath\)", strip)
       and q.has(r"SetButton\s*\{[^}]*qsTr\(\"Cancel preview\"\)[^}]*onClicked:\s*page\.previewPath\s*=\s*\"\"", strip)
       and q.count(r"visible:\s*page\.previewing", strip) == 2,
       "Wallpaper: Set wallpaper and Cancel preview stand beside the picks while a picture is tried out")
    region = stage + at_ + picks + step
    ok(stage and not re.search(r"\b(Process|Timer|SettingsStore|XMLHttpRequest|nyxus-set-wallpaper|nyxus-wallpaper-ctl)\b", region),
       "Wallpaper: the stage starts nothing and stores nothing of its own")
    ok(q.count(r"exec nyxus-set-wallpaper") == 1 and q.count(r"\bfunction applyPath\s*\(") == 1,
       "Wallpaper: there is still one way to set a wallpaper in the whole page")

    # the stage as a control, and how it is drawn
    ok(q.has(r"activeFocusOnTab:\s*true", stage) and q.has(r"Accessible\.role:\s*Accessible\.Button", stage)
       and q.has(r"\bFocusRing\s*\{[^}]*active:\s*wallSpot\.activeFocus", frame),
       # T-0187 (owner, 2026-12-24: "one consistent keyboard focus outline across all inputs, buttons, tabs, and rows"):
       # the stage's own 2 px rectangle in page.spotFocusInk is the shared FocusRing now.
       "Wallpaper: the stage takes Tab and wears the one focus outline")
    ok(q.has(r"readonly property bool lit\s*:\s*spotHov\.hovered\s*\|\|\s*wallSpot\.activeFocus", stage) and q.count(r"\bwallSpot\.lit\b", stage) >= 3,
       "Wallpaper: hover and keyboard focus light the frame, the rule and the arrows")
    ok(q.has(r"border\.color:\s*page\.previewing\s*\?\s*page\.copper\s*:", frame),
       "Wallpaper: a preview wears the page's own 'only a preview' mark on the frame")
    n, plain = _texts_plain(q, stage)
    ok(n >= 3 and n == plain, "Wallpaper: every word on the stage is printed as plain text (a picture's name comes from its file)", (n, plain))
    ok(stage and not re.search(r"\"#[0-9A-Fa-f]{3,8}\"", region) and not re.search(r"Theme\.mb(K\d|Onyx|Jet|Glass)", region),
       "Wallpaper: the stage draws with tokens only (no colour written out, no dark fill of its own)")
    durs = re.findall(r"duration:\s*([^;}\n]+)", stage)
    ok(durs and all(d.strip().startswith("Theme.dur") for d in durs) and not q.has(r"Animation\.Infinite|loops\s*:", stage),
       "Wallpaper: every motion on the stage runs on the theme's clock, and nothing loops", durs)
    # "The live sky": the label when the sky is on and no picture stands under it (T-0252)
    ok(stage and set(_reused(q, region)) <= {"The live sky"}, "Wallpaper: the stage adds no string the page did not already hold", _reused(q, region))

    # what had to stay as it was
    ipc = q.after(r"\bIpcHandler\s*")
    ok(ipc and q.has(r"target:\s*\"wallpaper\"", ipc) and all(q.has(r"function %s\(" % f, ipc) for f in ("preview", "apply", "state")),
       "Wallpaper: the scriptable door (preview, apply, state) is as it was")
    ap = q.after(r"\bfunction applyPath\s*\(")
    ok(q.has(r"if\s*\(applyProc\.running\s*\|\|\s*!path\)\s*return", ap) and q.has(r"\[ -f \"\$1\" \] && \[ -r \"\$1\" \]", ap)
       and q.has(r"exec nyxus-set-wallpaper \"\$1\"',\s*\"sh\",\s*path\]", ap) and "page.applySkyFor(" in ap,
       "Wallpaper: applyPath still checks the file, hands the path over as an argument and switches the sky so the picture is seen")
    ok(q.has(r"gio trash -- \"\$f\"") and q.has(r"function deleteBlock\(") and q.has(r"rec\.path\s*===\s*page\.currentPath\)\s*return"),
       "Wallpaper: a picture still goes to the Trash (never removed), and never the one in use")
    ok(q.has(r"nyxus-wallpaper-ctl list") and q.has(r"page\.ctl\(\[\"cycle\",\s*v\s*\?\s*\"on\"\s*:\s*\"off\"\]\)")
       and q.has(r"keys:\s*\[\"sky_mode\",\s*\"layered_wall_base\",\s*\"living_wallpaper\",\s*\"saver_style\"\]"),   # T-0199: the glass planet has no switch in 2.0
       "Wallpaper: the list, the slideshow switch and the reset row are as they were")
    ok(q.has(r"sourceComponent:\s*SetHero\s*\{") and q.has(r"SetButton\s*\{[^}]*qsTr\(\"Surprise me\"\)"),
       "Wallpaper: the hero and its actions are still there under the stage")


# ── 5. strings and icons ─────────────────────────────────────────────────────────────────────────
def pot_ids(ctx):
    out, cur, buf, on = set(), None, "", False
    with open(os.path.join(ROOT, "i18n", "nyxus-shell.pot"), encoding="utf-8") as fh:
        for ln in fh:
            ln = ln.rstrip("\n")
            if ln.startswith("msgctxt "):
                cur, on = json.loads(ln[8:]), False
            elif ln.startswith("msgid "):
                buf, on = json.loads(ln[6:]), True
            elif ln.startswith('"') and on:
                buf += json.loads(ln)
            elif on:
                if cur == ctx + "|":
                    out.add(buf)
                on = False
    return out


def part_strings():
    for name in FILES:
        q = Qml(name)
        have, missing = set(x.replace("\\", "") for x in pot_ids(name[:-4])), []       # (the builder drops a lone backslash)
        for lit in re.findall(r"\bqsTr\(\s*(\"(?:[^\"\\\n]|\\.)*\")", q.code):
            try:
                s = json.loads(lit)
            except ValueError:
                s = lit[1:-1]
            if s.replace("\\", "") not in have:
                missing.append(s)
        ok(not missing, "strings: every string of %s is in the catalogue already (the pass added none)" % name, sorted(set(missing))[:8])


def main():
    for name in FILES:
        ok(os.path.exists(os.path.join(ROOT, name)), "%s is in the tree" % name)
    if fails:
        return 1
    with tempfile.TemporaryDirectory() as tmp:
        part_lint(tmp)
        part_gates(tmp)
        part_personal(tmp)
    part_setpage()
    part_settings()
    part_weather()
    part_tasks()
    part_photos()
    part_archive()
    part_archive_card()
    part_archive_preview()
    part_sound()
    part_about()
    part_appearance()
    part_network()
    part_wallpaper()
    part_strings()
    print("\n%s: %d check(s) failed" % ("FAIL" if fails else "PASS", fails))
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main())
