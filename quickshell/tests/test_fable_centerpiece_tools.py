#!/usr/bin/env python3
"""test_fable_centerpiece_tools.py [TREE]: the centerpiece pass on Hardware, Calculator, Reader and the picture Viewer.

  (4b) the Graphics card of the vitals stage, run on fixtures under node: a machine with two graphics cards, with one,
       with none, with one asleep, with three, with five, with a workstation card's long name, and one read in
       Fahrenheit. Every figure of a row must be that card's own (VER-0246 B1), every card must be listed (VER-0346 S4),
       a long name must still be handed to the card (S7) and a temperature is converted before it is rounded (S2); the
       old faults are planted back to prove the fixtures catch them.

  1. Qt 6 qmllint reads each of the four files with no error (the linter is first proved on a planted fault)
  2. the design gates, judged on these four files alone against the allowance each gate has on record for them
     (corners, one-surface, scale, plaintext; each scanner is first proved on a planted fault), and the contrast
     floor of the theme they all draw with
  3. no personal string in any of the four: the repository's own public-tree gate, run on copies of them
  4. each centerpiece and its small details are there AND wired to real state (a stage nobody feeds, a key light
     no key wears or a drawer with no door would all pass a plain "is the word in the file" check)
  5. every string of the four files is in the catalogue, the new ones are translated, and every icon named is drawn
  6. things carry their own colour: a kind of device and a kind of file take the colours the icon set gives them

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
FILES = ["Hardware.qml", "Calculator.qml", "Reader.qml", "Viewer.qml"]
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
    with cf.ThreadPoolExecutor(max_workers=4) as ex:
        for name, (rc, errs, out) in zip(FILES, ex.map(lambda n: lint(tool, os.path.join(ROOT, n)), FILES)):
            ok(rc == 0 and not errs, "qmllint: %s has no error" % name, errs or out[-600:])


# ── 2. the design gates, on these four files ─────────────────────────────────────────────────────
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
    ok(rc == 0, "no personal string in the four files", out[-700:])


# ── 4. the centerpieces ──────────────────────────────────────────────────────────────────────────
def part_hardware():
    q = Qml("Hardware.qml")
    card = q.after(r"\bcomponent VitalCard\s*:\s*Item\b")
    ok(card, "Hardware: the vitals card is one component")
    ok(q.has(r"\bFaceArc\s*\{", card) and q.has(r"frac:\s*vc\.shownFrac", card) and q.has(r"on:\s*vc\.posture", card),
       "Hardware: a card's gauge is a ring that takes its fill and its colour from the reading")
    # round 4 (VER-0346 S3): easing every arc after each reading cost three to four times the base's frames
    ok(not q.has(r"Behavior on frac\b", card) and not q.has(r"\bstill\b", card) and not q.has(r"\bwin\.still\b"),
       "Hardware: a new reading is drawn once, in its own place: no ring eases to it")
    ok(q.has(r"readonly property bool lit\s*:", card) and q.count(r"\bvc\.lit\b", card) >= 4,
       "Hardware: hover, focus and the open page light the card (rim, ring, badges)")
    ok(q.has(r"activeFocusOnTab:\s*true", card) and q.has(r"Accessible\.role:\s*Accessible\.Button", card)
       and q.has(r"\bFocusRing\s*\{", card) and q.has(r"Keys\.onPressed:", card) and q.has(r"Qt\.Key_Space", card),
       "Hardware: a card is a real button (Tab, Space / Enter, a focus ring, a role)")
    ok(q.has(r"model:\s*vc\.badges\.length\b", card) and q.has(r"readonly property string modelData\s*:\s*vcBadge\.index\s*<\s*vc\.badges\.length\s*\?\s*String\(vc\.badges\[vcBadge\.index\]\)", card),
       "Hardware: the spec micro-badges are drawn from the card's list, and a badge that changes keeps its pill")
    ok(q.has(r"scale:\s*\w+\.pressed\s*\?\s*0\.9\d+\s*:\s*1", card) and q.has(r"Behavior on scale\s*\{[^}]*Theme\.durInstant", card),
       "Hardware: a card gives under the press")
    stage = q.obj("vitalsStage")
    ok(stage and q.count(r"\bVitalCard\s*\{", stage) == 4, "Hardware: the stage holds four cards", q.count(r"\bVitalCard\s*\{", stage))
    tabs = set(re.findall(r"\bid:\s*\"(\w+)\",\s*label:", q.code))
    for ident, tab, feed in (("vitCpu", "CPU", "cpuBadges"), ("vitGpu", "Graphics", "gpuBadges"),
                             ("vitMem", "Memory", "memBadges"), ("vitDisk", "Storage", "diskBadges")):
        body = q.obj(ident)
        ok(body and q.has(r"win\.tab\s*=\s*\"%s\"" % tab, body) and tab in tabs and q.has(r"current:\s*win\.view\s*===\s*\"%s\"" % tab, body),
           "Hardware: the %s card opens the %s page, and is lit while that page is open" % (ident, tab))
        ok(q.has(r"badges:\s*win\.%s\b" % feed, body) and q.has(r"readonly property var %s\s*:" % feed),
           "Hardware: the %s card wears its own badges (%s)" % (ident, feed))
        ok(q.has(r"posture:\s*win\.(postureOf|gpuPosture)\(", body) and q.has(r"\bfrac:", body) and q.has(r"\bvalue:", body)
           and q.has(r"kicker:\s*qsTr\(", body),
           "Hardware: the %s card is fed its name, a reading, a fill and a posture" % ident)
        ok(all(q.has(r"\b%s:\s*vitalsStage\.card%s\(\d\)" % (k, f), body) for k, f in (("x", "X"), ("y", "Y"), ("width", "W")))
           and q.has(r"height:\s*vitalsStage\.cardH\b", body) and q.has(r"form:\s*vitalsStage\.cardForm\b", body),
           "Hardware: the %s card stands where, and in the form, the stage works out for it" % ident)
    post = q.after(r"\bfunction postureOf\s*\(")
    order = [post.find(t) for t in ("Theme.swaDangerMi", "Theme.swaWarnMi", "Theme.swaOkMi")]
    # T-0246: white until the limit, amber at it, red clearly above it (test_t0246_hardware_ring.py asks for every step)
    ok(post and all(p >= 0 for p in order) and q.has(r">=\s*red\s*\?\s*2\b", post) and q.has(r">=\s*limit\s*\?\s*1\b", post)
       and q.has(r"at\s*===\s*2\s*\?\s*Theme\.swaDangerMi\s*:\s*\(at\s*===\s*1\s*\?\s*Theme\.swaWarnMi\s*:\s*Theme\.swaOkMi\)", post),
       "Hardware: posture runs cool, warm, alert on the look's own status lights (no colour of its own)")
    ok(not re.search(r"#[0-9A-Fa-f]{6}\b", card + stage), "Hardware: the stage draws with tokens only (no colour written out)")
    # the rule scripts/check-theme-switch.py holds this file to (not even "transparent": both looks are token-built)
    lit = re.findall(r"\b(?:color|border\.color|borderColor|gradTop|gradMid|gradFoot)\s*:\s*\"[^\"]+\"", q.code)
    ok(not lit, "Hardware: no colour is written out by hand anywhere in the file", lit[:4])
    ok(q.has(r"readonly property int fullH\s*:\s*vitalsStage\.availH\s*<\s*640\s*\?\s*0\b", stage)
       and q.has(r"if\s*\(vitalsStage\.fullH\s*<=\s*0[^)]*\)\s*return\s*\"none\"", stage) and q.has(r"visible:\s*vitalsStage\.form\s*!==\s*\"none\"", stage),
       "Hardware: the stage steps aside when the window is too short for it")
    host = q.obj("pageHost")
    # T-0246: and under the line that says a reading failed, while it stands
    ok(host and q.has(r"anchors\.topMargin:\s*\(vitalsStage\.visible\s*\?\s*vitalsStage\.height\s*\+\s*Theme\.s4\s*:\s*0\)\s*\+\s*\(staleBanner\.visible\s*\?\s*staleBanner\.height\s*\+\s*Theme\.s4\s*:\s*0\)", host),
       "Hardware: the pages start under the stage, or at the top without it")
    page = r"\b(Hw[A-Z]\w*)\s*\{\s*id:\s*hw\w+;\s*win:\s*win\s*\}"
    pages, inside = set(re.findall(page, q.code)), set(re.findall(page, host))
    ok(len(pages) >= 8 and pages == inside, "Hardware: every page of the app stands under the stage", sorted(pages - inside))
    # round 3: depth and live detail on the one glass, and nothing that moves by itself
    ok(q.has(r"\bSetSpark\s*\{[^}]*values:\s*vc\.series", card) and q.has(r"on:\s*vc\.posture", card)
       and all(q.has(r"series:[^\n]*win\.hist\b", q.obj(i)) for i in ("vitCpu", "vitGpu", "vitMem")),
       "Hardware: a card draws the last minutes of its own reading as a trace (the history the pages already keep)")
    ok(q.has(r"FaceArc\s*\{[^}]*n:\s*27;[^}]*frac:\s*1\b", card), "Hardware: a fine scale runs round each gauge")
    jewel = q.obj("vcJewel")
    ok(jewel and jewel in card and q.has(r"270\s*\*\s*vc\.shownFrac", jewel) and q.has(r"Math\.cos\(vcJewel\.ang\)", jewel),
       "Hardware: a point of light rides the end of the ring's fill")
    ok(q.count(r"Theme\.soften\(Theme\.calTodayPool,", card) >= 4, "Hardware: the gauges stand on velvet plum, lit from above")
    moving = [m for m in re.findall(r"Behavior on (\w+)", card + stage) if m not in ("scale", "opacity")]
    ok(not re.search(r"\bTimer\s*\{|Animation\.Infinite|loops:", card + stage) and not moving,
       "Hardware: nothing on the stage moves by itself (only the press and the rim light ease)", moving)
    lanes = q.obj("vcLanes")
    ok(lanes and lanes in card and q.has(r"visible:\s*vc\.twin", lanes)
       and all(q.has(r"lane\.modelData\.%s\b" % k, lanes) for k in ("name", "frac", "load", "temp", "vram", "posture"))
       and q.count(r"textFormat:\s*Text\.PlainText", lanes) == 5,
       "Hardware: a lane prints one card's name, load, temperature and memory, as plain text")
    # VER-0346 S4: the head said "3 GPUs" over two lanes. Every card gets a lane, or the last line says how many more.
    more = q.obj("vcMore")
    ok(q.has(r"model:\s*vc\.twin\s*\?\s*vcLanes\.shown\s*:\s*0\b", lanes) and q.has(r"readonly property var modelData\s*:\s*lane\.index\s*<\s*vc\.lanes\.length\s*\?\s*vc\.lanes\[lane\.index\]", lanes)
       and not q.has(r"slice\(0,\s*\d+\)", lanes)
       and q.has(r"readonly property int shown\s*:\s*vc\.lanes\.length\s*<=\s*Math\.min\(4,\s*vcLanes\.fit\)\s*\?\s*vc\.lanes\.length\s*:", lanes)
       and more and more in lanes and q.has(r"vc\.moreNote\.arg\(vc\.lanes\.length\s*-\s*vcLanes\.shown\)", more)
       and q.has(r"moreNote:\s*qsTr\(\"\+%1 more\"\)", q.obj("vitGpu")),
       "Hardware: every graphics card has a lane, and past the room the last line counts the rest")
    # VER-0346 B3: the temperature column was 40 px and cut "en reposo". A column is as wide as its widest entry.
    ok(q.has(r"\bfunction colW\s*\(key\)", card) and all(q.has(r"readonly property real %sW\s*:\s*vc\.colW\(\"%s\"\)" % (k, k), card) and q.has(r"width:\s*vc\.%sW\b" % k, lanes)
                                                        for k in ("load", "temp", "vram"))
       and not q.has(r"\bwidth:\s*\d+\b", lanes),
       "Hardware: a lane's columns are as wide as their widest entry (no fixed width cuts a word)")
    ok(q.has(r"opacity:\s*\(vc\.inside\s*\?\s*vcBadge\.x\s*\+\s*vcBadge\.width\s*<=\s*vcDetail\.width\s*\+\s*0\.5\s*:\s*vcBadgeRow\.x\s*\+\s*vcBadge\.x\s*>=\s*-0\.5\)\s*\?\s*1\s*:\s*0", card)
       and not q.has(r"clip:\s*true", card),
       "Hardware: a micro-badge is shown whole or not at all")
    # VER-0346 B1 / B2: our own words are never cut. Only what the MACHINE names (a card's model) may end in an ellipsis.
    at, elided = q.code.find(card), []
    for m in re.finditer(r"\belide:", card):
        span = block_at(q.bare, at + m.start())
        elided.append(q.code[span[0]:span[1]] if span else "")
    ok(len(elided) == 2 and all(q.has(r"objectName:\s*\"vName\"", b) and q.has(r"text:\s*(vc\.name|String\(lane\.modelData\.name\))", b) for b in elided),
       "Hardware: on a card only the machine's own name for a part may be shortened (two places, both the model's name)", len(elided))
    kick = q.obj("vcKicker")
    ok(kick and kick in card and q.has(r"text:\s*vc\.kicker", kick) and not re.search(r"\belide\b|\bwidth:|\bclip\b|wrapMode|maximumLineCount", kick),
       "Hardware: the part's name (CPU, GRAPHICS, MEMORY, STORAGE and their translations) has no box to be cut by")
    need = q.after(r"\bfunction need\s*\(form,\s*h\)")
    ok(need and need in card and "vc.kickW" in need and "vc.readW" in need and "vc.figW" in need and "vc.numsW" in need and "vc.moreW" in need and "vcMore" not in need
       and q.has(r"readonly property real kickW\s*:\s*Math\.ceil\(vcKicker\.implicitWidth\)", card),
       "Hardware: a card says how wide it must be for its own words (name, figure, reading, lane figures) to stand whole")
    ok(q.has(r"vitalsStage\.cards\[idx\[i\]\]\.need\(form,\s*h\)", stage) and q.has(r"\bfunction share\s*\(idx\)", stage)
       and q.has(r"even\s*\?\s*total\s*\*\s*vitalsStage\.weights\[idx\[i\]\]\s*/\s*sumW\s*:\s*n\[i\]\s*\+\s*spare\s*\*", stage),
       "Hardware: the stage gives no card less than it needs (an even share where that does it, else need plus a share of the rest)")
    # VER-0346 S7: one card with a long name showed its figures and no name. The name always has a place.
    detail = q.obj("vcDetail")
    ok(detail and detail in card and q.has(r"visible:\s*!vc\.twin\s*&&\s*\(vc\.pillar\s*\?\s*vc\.name\.length\s*>\s*0\s*:\s*width\s*>=\s*28\)", detail)
       and q.has(r"readonly property bool foot\s*:\s*!vc\.inside\s*&&\s*vc\.name\.length\s*>\s*0\s*&&\s*vc\.nameWide\s*>", detail)
       and q.has(r"readonly property bool readDown\s*:[^\n]*vc\.name\.length\s*===\s*0", card)
       and q.has(r"var nm\s*=\s*vc\.name\.length\s*\?\s*Math\.min\(vc\.nameLeast,\s*vc\.nameWide\)\s*:\s*0", need) and need.count("nm") >= 5,
       "Hardware: a model's name is never the thing left out (the foot line beside a small dial, the reading's line in a pillar)")
    ok(q.has(r"property bool keepReading\s*:\s*false", card) and q.has(r"vc\.keepReading\s*&&\s*vc\.readW\s*>\s*0\s*\?\s*Theme\.s3\s*\+\s*vc\.readW", need)
       and q.has(r"keepReading:\s*!!vitGpu\.head\s*&&\s*vitGpu\.head\.asleep", q.obj("vitGpu")),
       "Hardware: a sleeping card always says so (a temperature may give way in a narrow card, the word \"asleep\" may not)")
    form = q.after(r"readonly property string form\s*:")
    order = [form.find('"%s"' % f) for f in ("none", "row", "pillar", "small", "grid")]
    ok(form and form in stage and all(o >= 0 for o in order) and order == sorted(order) and q.count(r"vitalsStage\.fits\(", form) == 3
       and q.has(r"readonly property bool stacked\s*:\s*vitalsStage\.form\s*===\s*\"grid\"", stage),
       "Hardware: a narrow stage changes its arrangement (row, pillar, short row, two rows) before it would cut a name")
    # round 4, depth: the dial takes the height the stage has, and from 64 px the figure stands inside it
    ok(q.has(r"\bfunction dialFor\s*\(h,\s*form\)", card) and q.has(r"readonly property int dial\s*:\s*vc\.dialFor\(vc\.height,\s*vc\.form\)", card)
       and q.has(r"readonly property bool inside\s*:\s*vc\.pillar\s*\|\|\s*vc\.dial\s*>=\s*64\b", card)
       and q.has(r"Math\.min\(148,\s*Math\.floor\(vitalsStage\.availH\s*-\s*vitalsStage\.pageNeed\s*-\s*vitalsStage\.gap\)\)", stage),
       "Hardware: where the window has room the stage is tall (to 148 px) and its dials large, with the figure inside")
    # the stage takes only what the Overview under it can spare, and a narrow Overview (its facts wrap) needs more
    over, panel = Qml(os.path.join("hardware", "HwOverview.qml")), Qml(os.path.join("hardware", "HwPanel.qml"))
    ok(q.has(r"readonly property int pageNeed\s*:\s*Math\.max\(756,\s*Math\.ceil\(hwOverview\.needTall\)\)", stage)
       and over.has(r"readonly property real needTall\s*:\s*overHead\.implicitHeight\s*\+\s*hw\.spacing\s*\+\s*hw\.stageHeroH\s*\+\s*hw\.spacing\s*\+\s*factsPanel\.needH")
       and over.has(r"readonly property int stageHeroH\s*:\s*264\b") and not re.search(r"stageOn|hw\.height|hero\.tall", over.code[over.code.find("readonly property real needTall"):].split("\n")[0])
       and over.obj("factsPanel") and "Copy summary" in over.obj("factsPanel")
       and panel.has(r"readonly property real needH\s*:\s*panelCol\.implicitHeight\s*\+\s*2\s*\*\s*Theme\.s5") and panel.obj("panelCol"),
       "Hardware: the stage's height leaves the Overview all it needs at its width (\"Copy summary\" is never pushed out)")
    # two rows of two (a long name in a narrow window: ALMACENAMIENTO at 860 px) take a second card's height from the
    # page: seen in Spanish at 860x800, where the Overview lost VOLUMES and its button. Only where the short form fits.
    flat = over.code[over.code.find("readonly property real needFlat"):].split("\n")[0]
    ok(over.has(r"readonly property real needFlat\s*:\s*overHead\.implicitHeight\s*\+\s*hw\.spacing\s*\+\s*112\s*\+\s*hw\.spacing\s*\+\s*factsPanel\.needH")
       and not re.search(r"stageOn|hw\.height|hero\.tall", flat)
       and q.has(r"return\s+vitalsStage\.availH\s*-\s*2\s*\*\s*\(vitalsStage\.smallH\s*\+\s*vitalsStage\.gap\)\s*>=\s*Math\.ceil\(hwOverview\.needFlat\)\s*\?\s*\"grid\"\s*:\s*\"none\"", form)
       and not q.has(r"return\s+\"grid\"\s*;", form),
       "Hardware: the stage stacks into two rows only where the Overview under it keeps every line; else it steps aside")
    peak = q.obj("vcPeak")
    ok(peak and peak in card and q.has(r"vc\.series", peak) and not re.search(r"Behavior|Animation|Timer", peak),
       "Hardware: a large dial marks the highest reading of its own history on the scale, and the mark is still")
    over = Qml(os.path.join("hardware", "HwOverview.qml"))
    ok(q.has(r"readonly property bool stageOn\s*:\s*vitalsStage\.visible") and over.has(r"readonly property int tallH\s*:\s*hw\.win\.stageOn\s*\?\s*hw\.stageHeroH\s*:\s*300")
       and over.has(r"Layout\.preferredHeight:\s*hero\.tall\s*\?\s*hero\.tallH\s*:\s*112"),
       "Overview: under the stage the hero gives back its spare height, so the panels keep their rows")
    ok(over.has(r"readonly property bool tall\s*:\s*hw\.height\s*>=\s*\(hw\.win\.stageOn\s*\?\s*\d+\s*:\s*760\)"),
       "Overview: under the stage the machine keeps its drawing in the height the stage leaves it")
    ok(q.has(r"sizeKey:\s*\"hardware-3\"") and q.has(r"implicitHeight:\s*948\b"),
       "Hardware: the window opens tall enough for the stage and the overview's own hero (and forgets the old saved size)")


# ── 4b. the Graphics card on fixtures: two cards, one, none (VER-0246 B1) ───────────────────────
# The real functions are cut out of Hardware.qml and run under node on three machines. Every figure of a row must be
# that row's own card's; the old card paired the headline card's load with the warmest card's temperature and memory
# and the last adapter's name.
NVIDIA = {"detected": True, "slot": "0000:01:00.0", "vendor": "nvidia", "name": "NVIDIA GeForce RTX 5050 Laptop GPU",
          "util": 15, "temp": 52, "mem_total": 8151, "sleeping": False}
RADEON = {"detected": True, "slot": "0000:65:00.0", "vendor": "amd", "name": "HawkPoint1 [Radeon 760M / 780M Graphics]",
          "util": 5, "temp": 61, "mem_total": 512, "sleeping": False}            # the warmer of the two, and listed first
ASLEEP = {"detected": True, "slot": "0000:01:00.0", "vendor": "nvidia", "name": "NVIDIA GeForce RTX 5050 Laptop GPU",
          "sleeping": True, "mem_total_seen": 8151}
IRIS = {"detected": True, "slot": "0000:00:02.0", "vendor": "intel", "name": "Intel Corporation Iris Xe Graphics",
        "util": 22, "temp": None, "sleeping": False}
ARC = {"detected": True, "slot": "0000:03:00.0", "vendor": "intel", "name": "Intel Arc A770 Graphics", "util": 7, "temp": 41,
       "mem_total": 16384, "sleeping": False}
LONG = dict(NVIDIA, name="NVIDIA RTX PRO 6000 Blackwell Max-Q Workstation Edition", mem_total=24564)
HOT = dict(NVIDIA, util=99, temp=100.4)                                          # 100.4 C is 212.72 F: 213, never 212
MACHINES = {
    "three": {"gpus": [RADEON, NVIDIA, ARC], "gpu": NVIDIA, "displays": []},
    "five": {"gpus": [RADEON, NVIDIA, ARC, dict(ARC, slot="0000:04:00.0"), dict(RADEON, slot="0000:05:00.0")], "gpu": NVIDIA, "displays": []},
    "long": {"gpus": [LONG], "gpu": LONG, "displays": [{"name": LONG["name"]}]},
    "hot_f": {"gpus": [HOT, RADEON], "gpu": HOT, "displays": [], "fahrenheit": True},
    "two": {"gpus": [RADEON, NVIDIA], "gpu": NVIDIA, "displays": [{"name": NVIDIA["name"]}, {"name": RADEON["name"]}]},
    "two_asleep": {"gpus": [RADEON, ASLEEP], "gpu": ASLEEP, "displays": [{"name": NVIDIA["name"]}, {"name": RADEON["name"]}]},
    "one": {"gpus": [IRIS], "gpu": IRIS, "displays": [{"name": IRIS["name"]}]},
    "none": {"gpus": [], "gpu": {"detected": False}, "displays": []},
    "none_named": {"gpus": [], "gpu": {"detected": False}, "displays": [{"name": "Red Hat, Inc. Virtio GPU"}]},
}
GPU_FUNCS = ("hasValue", "shortGpu", "vramStr", "toDisplay", "degSuffix", "tempText", "postureOf", "gpuDeck", "gpuPosture")
GPU_PROPS = (("var", "gpuLanes"), ("string", "gpuName"), ("var", "gpuBadges"))


def gpu_harness(q, deck_edit=None, lanes_edit=None):
    """A node script: the window's own GPU functions and feeds, run on MACHINES. `deck_edit` plants a fault in gpuDeck,
    `lanes_edit` one in gpuLanes."""
    js = ["const Theme = { swaDangerMi: 'bad', swaWarnMi: 'hot', swaOkMi: 'live' };", "function qsTr(t) { return t; }",
          "const MACHINES = %s;" % json.dumps(MACHINES), "const out = {};", "for (const key of Object.keys(MACHINES)) {",
          "  const win = { warnTemp: 80, fahrenheit: MACHINES[key].fahrenheit === true, gpus: MACHINES[key].gpus, gpu: MACHINES[key].gpu, displays: MACHINES[key].displays };"]
    for name in GPU_FUNCS:
        m = re.search(r"\bfunction %s\s*\(([^)]*)\)" % name, q.code)
        body = q.after(r"\bfunction %s\s*\(" % name)
        if not m or not body:
            return None
        if name == "gpuDeck" and deck_edit:
            body = deck_edit(body)
        js.append("  win.%s = function (%s) %s;" % (name, m.group(1), body))
    js.append("  win.gpuRows = win.gpuDeck(win.gpus, win.gpu); win.gpuHead = win.gpuRows.length ? win.gpuRows[0] : null;")
    for kind, name in GPU_PROPS:
        body = q.after(r"readonly property %s %s\s*:" % (kind, name))
        if not body:
            return None
        if name == "gpuLanes" and lanes_edit:
            body = lanes_edit(body)
        js.append("  win.%s = (function () %s)();" % (name, body))
    js += ["  out[key] = { rows: win.gpuRows, lanes: win.gpuLanes, name: win.gpuName, badges: win.gpuBadges };", "}",
           "console.log(JSON.stringify(out));"]
    return "\n".join(js)


def gpu_faults(got):
    """What is wrong with the harness's answer, as a list of words (empty = every card reads only itself)."""
    bad = []

    def want(cond, what):
        if not cond:
            bad.append(what)
    two = got["two"]
    want(len(two["rows"]) == 2 and len(two["lanes"]) == 2, "two cards: two rows and two lanes")
    if len(two["rows"]) == 2 and len(two["lanes"]) == 2:
        a, b = two["rows"]
        want(a["main"] and not b["main"] and a["slot"] == NVIDIA["slot"], "two cards: the headline card comes first")
        want("RTX 5050" in a["name"] and a["util"] == 15 and a["temp"] == 52 and a["vram"] == 8151, "two cards: the RTX row is all the RTX's")
        want("Radeon" in b["name"] and b["util"] == 5 and b["temp"] == 61 and b["vram"] == 512, "two cards: the Radeon row is all the Radeon's")
        la, lb = two["lanes"]
        want("RTX 5050" in la["name"] and la["load"] == "15 %" and "52" in la["temp"] and la["vram"] == "8.0 GiB" and abs(la["frac"] - 0.15) < 1e-9,
             "two cards: the RTX lane prints the RTX's load, temperature and memory")
        want("Radeon" in lb["name"] and lb["load"] == "5 %" and "61" in lb["temp"] and lb["vram"] == "512 MiB",
             "two cards: the Radeon lane prints the Radeon's load, temperature and memory")
        want(two["name"] == a["name"] and two["badges"] == ["8.0 GiB"], "two cards: the one-ring name and badge are the headline card's own name and memory")
    sl = got["two_asleep"]
    want(len(sl["rows"]) == 2 and sl["rows"][0]["asleep"] and sl["rows"][0]["util"] == -1 and sl["rows"][0]["temp"] == -1
         and sl["rows"][0]["vram"] == 8151 and sl["lanes"][0]["temp"] == "asleep" and sl["lanes"][0]["load"] == "0 %"
         and sl["lanes"][0]["frac"] == 0 and "61" in sl["lanes"][1]["temp"],
         "a sleeping card is listed asleep with the memory last seen, and borrows no figure from the other")
    one = got["one"]
    want(len(one["rows"]) == 1 and one["rows"][0]["util"] == 22 and one["rows"][0]["temp"] == -1 and one["rows"][0]["vram"] == -1
         and one["name"] == "Iris Xe" and one["badges"] == [] and len(one["lanes"]) == 1 and one["lanes"][0]["temp"] == "" and one["lanes"][0]["vram"] == "",
         "one card: its load and name, no temperature or memory made up")
    want(got["none"]["rows"] == [] and got["none"]["lanes"] == [] and got["none"]["badges"] == [] and got["none"]["name"] == "", "no card: nothing is shown")
    want(got["none_named"]["rows"] == [] and got["none_named"]["name"] == "Red Hat, Inc. Virtio GPU" and got["none_named"]["badges"] == [],
         "no card but one adapter in the inventory: its name alone, no figure")
    # VER-0346 S4: three cards are three lanes (and five are five: the card decides how many it has room to print)
    three, five = got["three"], got["five"]
    want(len(three["rows"]) == 3 and len(three["lanes"]) == 3 and [ln["load"] for ln in three["lanes"]] == ["15 %", "5 %", "7 %"]
         and "Arc A770" in three["lanes"][2]["name"] and "41" in three["lanes"][2]["temp"] and three["lanes"][2]["vram"] == "16.0 GiB",
         "three cards: three lanes, each its own card's")
    want(len(five["rows"]) == 5 and len(five["lanes"]) == 5, "five cards: five lanes handed to the card")
    # VER-0346 S7: a workstation card's long name is still handed over (it used to be a badge, shown whole or not at all)
    lng = got["long"]
    want(len(lng["rows"]) == 1 and "RTX PRO 6000 Blackwell" in lng["name"] and len(lng["name"]) > 40 and lng["badges"] == ["24.0 GiB"]
         and lng["name"] not in lng["badges"], "a long name: the name is the card's own line, not a badge")
    # VER-0346 S2: convert, then round
    hot = got["hot_f"]
    want(len(hot["lanes"]) == 2 and hot["lanes"][0]["temp"] == "213°F" and hot["lanes"][1]["temp"] == "142°F",
         "Fahrenheit: 100.4 C reads 213 (and 61 C reads 142)")
    return bad


def part_gpu_fixture(tmp):
    q = Qml("Hardware.qml")
    node = shutil.which("node")
    if not ok(node is not None, "node is on this machine (the Graphics card's functions are run on fixtures)"):
        return

    def run(tag, edit=None, lanes_edit=None):
        src = gpu_harness(q, edit, lanes_edit)
        if src is None:
            return None, "a function or feed of the Graphics card is not in Hardware.qml"
        path = os.path.join(tmp, "gpu_%s.js" % tag)
        with open(path, "w", encoding="utf-8") as fh:
            fh.write(src)
        r = subprocess.run([node, path], capture_output=True, text=True, timeout=60)
        if r.returncode != 0:
            return None, (r.stdout + r.stderr)[-600:]
        return json.loads(r.stdout), ""
    got, err = run("real")
    if not ok(got is not None, "Hardware: the Graphics card's functions run on the fixtures", err):
        return
    bad = gpu_faults(got)
    ok(not bad, "Hardware: on two cards, one card and none, every figure of a row is that card's own", bad)
    # the checker itself, proved on the old fault planted back: the name of the last card, the memory of the warmest
    for tag, edit in (("name", lambda b: b.replace("win.shortGpu(g.name)", "win.shortGpu(gpus[gpus.length - 1].name)")),
                      ("memory", lambda b: b.replace("? Number(g.mem_total)", "? Number(gpus[0].mem_total)")),
                      ("temperature", lambda b: b.replace("Number(g.temp) : -1", "Number(gpus[0].temp) : -1"))):
        planted, err = run(tag, edit)
        ok(planted is not None and gpu_faults(planted), "the fixtures catch a planted mix-up of the %s" % tag, err)
    # round 3's rounding of the Celsius before the conversion, planted back
    planted, err = run("rounding", None, lambda b: b.replace("win.tempText(r.temp)", "win.tempText(Math.round(r.temp))"))
    ok(planted is not None and any("Fahrenheit" in w for w in gpu_faults(planted)), "the fixtures catch a temperature rounded before it is converted", err)
    ok(q.has(r"win\.tempText\(r\.temp\)", q.after(r"readonly property var gpuLanes\s*:")) and q.has(r"win\.tempText\(vitGpu\.head\.temp\)", q.obj("vitGpu"))
       and not re.search(r"tempText\(Math\.round", q.code), "Hardware: the Graphics card hands a temperature over as it was read")
    # and nothing on the card or on the Overview's tile reads a second source
    gpu, stage = q.obj("vitGpu"), q.obj("vitalsStage")
    ok(gpu and not re.search(r"win\.gpu\b(?!Head|Rows|Lanes|Badges|Posture|Deck)|win\.gpus\b|win\.displays\b|gpuWarmest|gpuLoad", gpu),
       "Hardware: the Graphics card reads the deck alone (no second list, no warmest-of-all)")
    ok(not q.has(r"\bgpuWarmest\b") and not q.has(r"readonly property real gpuLoad\b"), "Hardware: the mixed feeds are gone from the file")
    ok(q.has(r"lanes:\s*win\.gpuLanes\.length\s*>\s*1\s*\?\s*win\.gpuLanes\s*:\s*\[\]", gpu)
       and q.has(r"readonly property bool twin\s*:\s*vc\.lanes\.length\s*>\s*1", q.after(r"\bcomponent VitalCard\s*:\s*Item\b")),
       "Hardware: two cards or more get a lane each; one card keeps the ring")
    ok(q.has(r"name:\s*win\.gpuName\b", gpu) and q.has(r"lanesNote:\s*qsTr\(\"%1 GPUs\"\)\.arg\(win\.gpuRows\.length\)", gpu),
       "Hardware: the Graphics card is handed its card's name as a name, and the count of the cards it lists")
    ok(q.has(r"readonly property var weights\s*:\s*\[1,\s*win\.gpuRows\.length\s*>\s*0\s*\?\s*1\.5\s*:\s*1,\s*1,\s*1\]", stage)
       and q.has(r"width:\s*vitalsStage\.cardW\(1\)", gpu),
       "Hardware: the Graphics card is the wide one whenever there is a card to name")
    over = Qml(os.path.join("hardware", "HwOverview.qml"))
    tile = over.obj("tGpu")
    ok(tile and "win.gpuHead" in tile and not re.search(r"win\.displays\[win\.displays\.length\s*-\s*1\]|win\.gpu\.util", tile),
       "Overview: the Graphics tile's figure and name are one card's (VER-0246 c)")


def part_calculator():
    q = Qml("Calculator.qml")
    key = q.after(r"\bcomponent CalcKey\s*:")
    ok(key, "Calculator: the key is one component")
    ok(q.has(r"readonly property bool down\s*:", key) and q.has(r"scale:\s*key\.down\s*\?\s*0\.9\d+\s*:\s*1", key)
       and q.has(r"Behavior on scale\s*\{[^}]*Theme\.durInstant", key), "Calculator: every key gives under the press, on the theme's clock")
    velvet, hero, light = q.obj("opVelvet"), q.obj("heroRing"), q.obj("pressLight")
    ok(velvet and q.has(r"visible:\s*key\.role\s*===\s*\"op\"", velvet) and q.count(r"Theme\.soften\(Theme\.calTodayPool,", velvet) == 2
       and q.has(r"\bgradient:\s*Gradient\b", velvet)
       # T-0185, changed: it demanded no border at all. The owner, 2026-12-24 ("theres purple in my system as well that all
       # needs to go", "i wanted it how how it looked not that long ago before the purple"): the pool is the glass's own
       # tone in the black-from-the-glass look, so there (and only there) an operator wears the kit's thin rim.
       and q.has(r"border\.width:\s*Theme\.mxBleed\s*\?\s*key\.bw\s*:\s*0", velvet) and q.count(r"\bborder\.", velvet) == 2,
       "Calculator: the operator column stands on its pool lit from above (only the operators; a thin rim in the black look only)")
    ok(hero and q.has(r"visible:\s*key\.prize\b", hero) and "Theme.swaAccFill" in hero, "Calculator: equals is the hero key")
    ok(light and q.has(r"opacity:\s*key\.down\s*\?", light), "Calculator: a pressed key lights")
    edge = q.obj("keyLight")
    ok(edge and q.has(r"height:\s*1\b", edge) and q.has(r"Theme\.mbA\(keyLight\.a\)", edge) and q.has(r"keyHov\.hovered", edge),
       "Calculator: every key catches the light along its upper edge, brighter under the pointer")
    ok(all(b and b in key for b in (velvet, hero, light, edge)), "Calculator: the key lights live in the key itself")
    ok(not re.search(r"\bTimer\s*\{|Animation\.Infinite|loops:", key), "Calculator: no key moves by itself")
    pool = q.obj("figurePool")
    ok(pool and q.has(r"RadialGradient\s*\{", pool) and q.count(r"Theme\.soften\(Theme\.calTodayPool,", pool) == 3
       and q.has(r"display\.answered", pool) and q.has(r"display\.typing", pool) and q.has(r"display\.swell", pool)
       and not q.has(r"Theme\.mbA\(", pool), "Calculator: the answer stands in a pool of velvet plum that deepens with the sum (no white haze)")
    ok(q.has(r"readonly property int heroPx\s*:\s*Math\.max\(38,\s*Math\.min\(60,") and q.has(r"Theme\.typePx\(win\.prog\s*\?\s*30\s*:\s*win\.heroPx\)")
       and q.has(r"readonly property int displayH\s*:[^\n]*\(win\.heroPx\s*-\s*38\)"),
       "Calculator: the answer's figure grows with the window, and the display with the figure")
    ok(q.has(r"\bprize:\s*true") or q.has(r"\bprize:\s*\w"), "Calculator: a key on the pad is named the prize")
    disp = q.obj("resultGlow")
    ok(disp and q.has(r"display\.answered", disp) and q.has(r"display\.typing", disp) and q.has(r"Behavior on opacity\s*\{[^}]*Theme\.dur", disp),
       "Calculator: the display's light follows the sum (typing, answered, error)")
    ok(q.has(r"onAnsweredChanged:\s*if\s*\(display\.answered\)\s*landSwell\.restart\(\)") and q.obj("landSwell"),
       "Calculator: an answer lands with a swell of light")
    ok(q.has(r"function onNoticeChanged\(\)\s*\{[^}]*win\.notice\s*===\s*qsTr\(\"Copied\"\)\)\s*copySpark\.restart\(\)") and q.obj("copySpark"),
       "Calculator: a copy runs a spark along the display's line")
    row = q.obj("noticeRow")
    ok(row and q.has(r"NyxIcon\s*\{[^}]*name:\s*\"check\"", row) and q.has(r"textFormat:\s*Text\.PlainText", row)
       and q.has(r"readonly property bool confirmed\s*:", row), "Calculator: the notice shows a tick when it is a confirmation")
    tape = q.obj("tapeRibbon")
    ok(tape and q.has(r"property bool tapeOpen\s*:\s*false") and q.has(r"win\.tapeOpen\s*\?", tape)
       and q.has(r"Behavior on h\s*\{[^}]*Theme\.dur", tape), "Calculator: the tape ribbon folds open and shut")
    ok(q.has(r"win\.tape\.slice\(0,\s*3\)", tape) and q.has(r"win\.useEntry\(", tape) and q.has(r"win\.copyText\(", tape)
       and q.has(r"\bfunction useEntry\s*\(") and q.has(r"\bfunction copyText\s*\("),
       "Calculator: a line of the tape can be taken back into the sum, or copied")
    fold = q.obj("tapeFold")
    ok(fold and fold in tape and q.has(r"win\.tapeOpen\s*=\s*!win\.tapeOpen", fold), "Calculator: the fold has its own door")
    # a short window keeps its keys (measured at 860 x 560: three tape lines cut the lowest row of keys)
    hm = re.search(r"readonly property int heroPx\s*:\s*Math\.max\(38,\s*Math\.min\(60,\s*Math\.round\(\(win\.width - 2 \* Theme\.s8\) / 11\),\s*Math\.round\(\(win\.height - (\d+)\) / (\d+)\)\)\)", q.src if hasattr(q, "src") else read("Calculator.qml"))
    hero = (lambda w, h: max(38, min(60, round((w - 48) / 11), round((h - int(hm.group(1))) / int(hm.group(2)))))) if hm else (lambda w, h: -1)
    ok(hm and hero(860, 560) == 38 and hero(400, 720) == 38 and hero(1180, 948) == 60 and hero(1920, 996) == 60,
       "Calculator: the answer is 1.0's size in the smallest and in a short window, and full size where there is room",
       [hero(860, 560), hero(400, 720), hero(1180, 948)])
    ok(q.has(r"readonly property int tapeMax\s*:\s*win\.height >= 680 \? 3 : \(win\.height >= 620 \? 2 : 1\)")
       and q.has(r"win\.tapeOpen\s*\?\s*Math\.min\(win\.tapeMax,\s*win\.tape\.length\)\s*:\s*1", tape)
       and q.has(r"TapHandler\s*\{\s*id: foldTap;\s*enabled: win\.tapeMax > 1", fold),
       "Calculator: a short window unfolds only as many tape lines as leave the keys their height")
    ok(q.has(r"visible:\s*display\.visible\s*&&\s*!win\.prog\s*&&\s*!win\.panelOpen\s*&&\s*win\.tape\.length\s*>\s*0", tape),
       "Calculator: the ribbon keeps out of the programmer pad and the open panel")


def part_reader():
    q = Qml("Reader.qml")
    line, fill = q.obj("readLine"), q.obj("readFill")
    ok(line and q.has(r"visible:\s*win\.mode\s*===\s*\"read\"\s*&&\s*win\.hasDoc", line), "Reader: the reading line shows while a book is open")
    ok(fill and fill in line and q.has(r"width:\s*Math\.round\(readLine\.width\s*\*\s*win\.progress\)", fill)
       and q.has(r"Behavior on width\s*\{[^}]*Theme\.dur", fill) and q.has(r"\bproperty real progress\b|\breadonly property real progress\b"),
       "Reader: its fill is the reader's own progress")
    ok(q.has(r"Repeater\s*\{\s*model:\s*win\.lineMarks", line) and q.has(r"readonly property var lineMarks\s*:"),
       "Reader: bookmarks and highlights are mapped on the line")
    marks = q.after(r"readonly property var lineMarks\s*:")
    ok(marks and q.has(r"void win\.marksRev", marks) and q.has(r"void win\.hlRev", marks) and q.has(r"win\.fracOfPlace\(", marks)
       and q.has(r"\bfunction fracOfPlace\s*\("), "Reader: the map follows every bookmark and highlight as it is made")
    rib = q.obj("ribbon")
    ok(rib and q.has(r"readonly property bool set\s*:\s*win\.markedHere", rib) and q.has(r"win\.toggleMark\(\)", rib)
       and q.has(r"\bfunction toggleMark\s*\("), "Reader: the ribbon is this page's bookmark, and a press sets or lifts it")
    ok(q.has(r"\bShape\s*\{", rib) and q.has(r"fillColor:\s*win\.ribbonInk", rib) and q.has(r"readonly property color ribbonInk\s*:"),
       "Reader: the ribbon is drawn in the page's own link colour")
    step = q.after(r"\bfunction measureStep\s*\(")
    ok(step and q.has(r"Math\.max\(420,\s*Math\.min\(1100,", step) and q.has(r"win\.setPref\(\"width\"", step)
       and q.has(r"\bfunction setPref\s*\("), "Reader: the line measure steps inside the reader's own limits and is kept")
    ok(q.has(r"onTapped:\s*win\.measureStep\(-1\)") and q.has(r"onTapped:\s*win\.measureStep\(1\)") and q.has(r"text:\s*win\.measureText\b"),
       "Reader: the bar has narrower, wider and a readout of the measure")
    # VER-0346 S6: the tips were the word "Width" and a sign, and "Width" had no Spanish or French
    ok(q.has(r"tip:\s*qsTr\(\"Narrower column\"\);\s*onTapped:\s*win\.measureStep\(-1\)") and q.has(r"tip:\s*qsTr\(\"Wider column\"\);\s*onTapped:\s*win\.measureStep\(1\)")
       and all(tsv(lang).get(w, "").strip() for lang in ("es", "fr") for w in ("Narrower column", "Wider column", "Width")),
       "Reader: both measure keys say what they do, in Spanish and French as well")
    lamp = q.obj("lamp")
    ok(lamp and q.has(r"RadialGradient\s*\{", lamp) and q.has(r"win\.mode\s*===\s*\"shelf\"|win\.mode\s*!==\s*\"read\"", lamp),
       "Reader: the library opens under a lamp, and the lamp is the library's alone")
    ok(q.count(r"Theme\.soften\(Theme\.calTodayPool,", lamp) == 4 and not q.has(r"Theme\.mbA\(", lamp),
       "Reader: the lamp is velvet plum, not a white haze on the glass")
    # VER-0346 S5: the light was cut by a straight line under the toolbar. The round now holds its whole light: the box
    # starts at the toolbar (y 0), the round touches that line and no further, and the last stop is nothing.
    ok(q.has(r"\by:\s*0\b", lamp) and q.has(r"height:\s*2\s*\*\s*lamp\.fall", lamp) and q.has(r"centerY:\s*lamp\.fall", lamp)
       and q.has(r"centerRadius:\s*lamp\.fall", lamp) and q.has(r"focalY:\s*lamp\.head", lamp)
       and q.has(r"readonly property real head\s*:\s*Math\.min\(72,\s*lamp\.fall\s*\*\s*0\.\d+\)", lamp)
       and q.has(r"position:\s*1\.0;\s*color:\s*Theme\.soften\(Theme\.calTodayPool,\s*0\)", lamp)
       and q.has(r"transform:\s*Scale\s*\{\s*origin\.x:\s*lamp\.reach;\s*xScale:\s*lamp\.reach\s*/\s*lamp\.fall", lamp)
       and not q.has(r"\bclip:\s*true", lamp),
       "Reader: the lamp's light ends inside its own round (nothing at the toolbar's line, no square edge)")
    edges = q.obj("bookEdges")
    ok(edges and q.has(r"visible:\s*win\.mode\s*===\s*\"read\"\s*&&\s*win\.hasDoc\s*&&\s*win\.isBook", edges)
       and q.has(r"readonly property int turned\s*:\s*1\s*\+\s*Math\.round\(3\s*\*[^\n]*win\.progress", edges)
       and q.has(r"readonly property int ahead\s*:\s*5\s*-\s*bookEdges\.turned", edges)
       and q.has(r"model:\s*bookEdges\.turned", edges) and q.has(r"model:\s*bookEdges\.ahead", edges),
       "Reader: the page stands between the leaves turned and the leaves to come, and the count is the reading itself")
    ok(q.count(r"Theme\.soften\(win\.overInk,", edges) >= 4 and not re.search(r"\bTimer\s*\{|Animation|Behavior", edges),
       "Reader: the book's edges are drawn in the page's own ink and never move")
    ok(not re.search(r"#[0-9A-Fa-f]{6}\b", line + rib + lamp + edges), "Reader: line, ribbon, lamp and edges draw with tokens and the page palette only")


def part_viewer():
    q = Qml("Viewer.qml")
    stage = q.obj("stage")
    well = q.around(r"\bRoseFace\s*\{\s*asWell:\s*true;\s*roseRadius:")
    ok(well and well in stage and q.has(r"\bwellKeep:\s*true", well), "Viewer: the picture well is the one well the look keeps (black behind a picture)")
    dark = q.obj("darkroom")
    ok(dark and dark in stage and q.has(r"visible:\s*win\.fullscreen\s*\|\|\s*win\.current\.length\s*>\s*0", dark)
       and q.has(r"color:\s*Theme\.swaVoid", dark) and q.has(r"radius:\s*win\.fullscreen\s*\?\s*0\s*:\s*Theme\.r2", dark),
       "Viewer: a picture stands on content black from lip to lip of the stage, and to every edge of it in fullscreen")
    lip = q.obj("darkLip")
    ok(lip and lip in dark and q.has(r"visible:\s*!win\.fullscreen", lip) and q.has(r"height:\s*1\b", lip) and q.has(r"Theme\.mbA\(", lip),
       "Viewer: one hairline of light runs along the darkroom's upper lip")
    hold = q.obj("holder")
    ok(q.has(r"scale:\s*holder\.settle", hold) and q.has(r"id:\s*zoomSettle;[^}]*property:\s*\"settle\";\s*to:\s*1;\s*duration:\s*Theme\.dur", hold),
       "Viewer: a zoom settles onto its new size on the theme's clock")
    zoomed = q.after(r"\bfunction onCurScaleChanged\s*\(")
    ok(zoomed and q.has(r"mode\s*===\s*\"fit\"\s*&&\s*win\.zoom\s*===\s*\"fit\"\)\)\s*return", zoomed)
       and q.has(r"Math\.max\(0\.9\d,\s*Math\.min\(1\.0\d,", zoomed), "Viewer: only an asked-for zoom is eased, and only by a breath")
    ok(q.has(r"opacity:\s*holder\.arrive", hold) and q.has(r"id:\s*arriveAnim;[^}]*from:\s*0;\s*to:\s*1;\s*duration:\s*Theme\.dur", hold)
       and q.has(r"transform:\s*Translate\s*\{\s*x:\s*\(1\s*-\s*holder\.arrive\)\s*\*\s*holder\.arriveDir", hold),
       "Viewer: the next picture comes up out of the dark from the side it came from")
    came = q.around(r"\bfunction onStatusChanged\s*\(\)\s*\{\s*if\s*\(pic\.status")
    ok(came and q.has(r"pic\.status\s*!==\s*Image\.Ready\s*\|\|\s*!holder\.fresh\)\s*return", came) and q.has(r"arriveAnim\.restart\(\)", came),
       "Viewer: it waits for the picture, never the picture for it")
    ok(q.has(r"property real arrive:\s*1\b", hold), "Viewer: a picture that was never stepped to is simply there")
    edge = q.obj("printEdge")
    ok(edge and edge in hold and q.has(r"anchors\.margins:\s*-1\b", edge) and q.has(r"color:\s*Theme\.mbA\(0\)", edge)
       and q.has(r"border\.color:\s*Theme\.mbA\(", edge),
       "Viewer: a hairline marks where the picture ends, outside the picture")
    # round 4, depth: a frame round the picture with a depth of its own, which never draws on the picture
    mount = q.obj("mount")
    ok(mount and mount in hold and edge in mount and q.has(r"readonly property int pad\s*:\s*win\.mountPad", mount)
       and q.has(r"visible:\s*mount\.pad\s*>\s*0\s*&&\s*pic\.status\s*===\s*Image\.Ready", mount)
       and q.has(r"readonly property int mountPad\s*:\s*win\.fullscreen\s*\?\s*0\s*:\s*Math\.max\(12,\s*Math\.min\(24,")
       and q.has(r"readonly property real fitScale\s*:[^\n]*\n[^\n]*stage\.width\s*-\s*2\s*\*\s*win\.mountPad\)\s*/\s*win\.effW[^\n]*stage\.height\s*-\s*2\s*\*\s*win\.mountPad\)\s*/\s*win\.effH"),
       "Viewer: the picture stands in a mount, in a margin the fit leaves for it (none in fullscreen)")
    inward = [float(v) for v in re.findall(r"anchors\.margins:\s*(-?\d+)\b", mount)]
    ok(mount and "Theme.calTodayPool" in mount and "Theme.swaVoid" in mount and q.count(r"Theme\.mbA\(", mount) >= 4
       and not re.search(r"#[0-9A-Fa-f]{6}\b|Behavior|Animation|Timer|opacity:\s*0\.\d", mount) and all(v < 0 for v in inward)
       and hold.find(mount) < hold.find("id: pic"),
       "Viewer: the mount is black, plum glass and white light, lies outside and under the picture, and is still", inward)
    ok(q.count(r"Theme\.soften\(Theme\.calTodayPool,", dark) == 3 and q.has(r"model:\s*win\.fullscreen\s*\?\s*\[\]\s*:\s*\[0,\s*1,\s*2,\s*3\]", dark)
       and q.obj("darkFloor") in dark and not re.search(r"Behavior|Animation|Timer", dark),
       "Viewer: the well has walls (plum at the lip, black a few steps in) and a floor line, none of it in fullscreen")
    pill = q.obj("zoomCap")
    ok(pill and q.has(r"opacity:\s*\(win\.chromeShown\s*\|\|", pill) and q.has(r"Behavior on opacity\s*\{[^}]*Theme\.durBase", pill),
       "Viewer: the HUD pill fades when the pointer rests on the picture")
    ok(q.has(r"Math\.round\(win\.curScale\s*\*\s*100\)\s*\+\s*\"%\"", pill) and q.has(r"win\.toggleFit\(\)", pill)
       and q.has(r"\bfunction toggleFit\s*\("), "Viewer: the pill reads the zoom and holds the 1:1 / whole-picture key")
    # VER-0346 S1: a wider pill cost the filmstrip three pictures (the strip keeps the pill's width clear on BOTH sides).
    # The pill is the zoom alone again, four keys; the measure stands in a capsule of its own in the other corner.
    row, strip_cap = q.obj("zoomRow"), q.obj("stripCap")
    ok(row and row in pill and q.count(r"\bPhotosBtn\s*\{", row) == 4 and not re.search(r"dimsText|exifOpen|win\.index|hudCount|hudRule", pill)
       and q.has(r"width:\s*zoomRow\.implicitWidth\s*\+\s*2\s*\*\s*Theme\.s2", pill),
       "Viewer: the pill holds the zoom alone (the filmstrip keeps every picture it showed before)", q.count(r"\bPhotosBtn\s*\{", row))
    ok(strip_cap and q.has(r"zoomCap\.width", strip_cap) and not re.search(r"measureCap|exifDrawer", strip_cap),
       "Viewer: the filmstrip's width answers to the zoom alone, never to the measure or the drawer")
    cap, dims = q.obj("measureCap"), q.obj("dimsBtn")
    ok(cap and dims and dims in cap and cap not in pill and q.has(r"mark:\s*win\.dimsText", dims) and q.has(r"win\.exifOpen\s*=\s*!win\.exifOpen", dims)
       and q.has(r"on:\s*win\.exifOpen", dims) and q.has(r"anchors\.left:\s*parent\.left", cap) and q.has(r"anchors\.bottom:\s*parent\.bottom", cap),
       "Viewer: the picture's measure stands in the corner across from the zoom, and is the drawer's door")
    ok(q.has(r"readonly property bool clear\s*:\s*!stripCap\.visible\s*\|\|\s*measureCap\.x\s*\+\s*measureCap\.width\s*\+\s*Theme\.s3\s*<=\s*stripCap\.x", cap)
       and q.has(r"readonly property bool wanted\s*:[^\n]*measureCap\.clear", cap) and q.has(r"visible:\s*opacity\s*>\s*0\.01\s*&&\s*measureCap\.wanted", cap),
       "Viewer: where the filmstrip would touch the measure, the measure is not shown (the strip comes first)")
    # VER-0346 B4: the drawer lay over the filmstrip and took its clicks. It stands on the strip's upper line.
    drawer = q.obj("exifDrawer")
    ok(drawer and q.has(r"readonly property real floorY\s*:\s*stripCap\.visible\s*\?\s*Math\.min\(stripCap\.y,\s*measureCap\.y\)\s*:\s*measureCap\.y", drawer)
       and q.has(r"readonly property real restY\s*:\s*exifDrawer\.floorY\s*-\s*Theme\.s3\s*-\s*exifDrawer\.height", drawer)
       and q.has(r"\by:\s*exifDrawer\.restY\s*\+\s*\(1\s*-\s*exifDrawer\.lift\)\s*\*\s*Theme\.s4", drawer),
       "Viewer: the drawer stands above the filmstrip's upper line, never on the strip")
    ok(q.has(r"readonly property bool besideKey\s*:\s*prevCap\.visible\s*&&", drawer) and q.has(r"readonly property bool room\s*:\s*exifDrawer\.restY\s*>=\s*exifDrawer\.ceilY", drawer)
       and q.has(r"readonly property real maxW\s*:", drawer) and q.has(r"width:\s*Math\.min\(exifDrawer\.maxW,", drawer),
       "Viewer: the drawer steps beside the previous-picture key, stays inside the stage, and stays shut where it has no clear place")
    ok(q.has(r"readonly property bool open\s*:\s*win\.exifOpen\s*&&\s*measureCap\.wanted\s*&&[^\n]*exifDrawer\.room", drawer) and q.has(r"Behavior on lift\s*\{[^}]*Theme\.dur", drawer)
       and q.has(r"opacity:\s*exifDrawer\.lift\s*\*\s*measureCap\.opacity", drawer) and q.has(r"visible:\s*opacity\s*>\s*0\.01\s*&&\s*measureCap\.visible", drawer),
       "Viewer: the drawer rises over the measure and fades with it (a drawer that is not seen takes no click)")
    ok(q.has(r"\bl\s*=\s*win\.exifLines", drawer) and q.has(r"model:\s*exifDrawer\.rows", drawer)
       and q.has(r"textFormat:\s*Text\.PlainText", drawer) and q.has(r"elide:\s*Text\.ElideRight", drawer),
       "Viewer: the drawer prints what the file says as plain text, cut to fit")
    # Its words stand on a photograph, so the capsule's dark body must be drawn; the kit draws it only for a plate
    # under its "card" height (SwaPool `big`), and the drawer's tallest state has to stay under that.
    big = re.search(r"readonly property bool big:\s*sp\.height\s*>=\s*(\d+)", read("SwaPool.qml"))
    row = re.search(r"readonly property int rowH:\s*(\d+)", drawer)
    theme = read("Theme.qml")
    gap = {k: int(re.search(r"readonly property int %s:\s*(\d+)" % k, theme).group(1)) for k in ("s2", "s4")}
    capped = q.has(r"height:\s*Math\.min\(2,\s*Math\.max\(1,\s*exifDrawer\.rows\.length\)\)\s*\*\s*exifDrawer\.rowH\s*\+\s*"
                   r"\(exifDrawer\.rows\.length\s*>\s*1\s*\?\s*Theme\.s2\s*:\s*0\)\s*\+\s*2\s*\*\s*Theme\.s4", drawer)
    tallest = 2 * int(row.group(1)) + gap["s2"] + 2 * gap["s4"] if row else 0
    ok(big and row and capped and 0 < tallest < int(big.group(1)),
       "Viewer: the drawer is never tall enough to lose its dark body (two short rows at most)",
       (tallest, big.group(1) if big else None, capped))
    ok(q.count(r"\brow:\s*[01]\b", lines_of(q)) == 5, "Viewer: each reading knows its row of the drawer")
    ok(q.has(r"exifHov\.hovered", cap) and q.has(r"HoverHandler\s*\{\s*id:\s*exifHov\s*\}", drawer), "Viewer: the measure stays while the pointer reads the drawer")
    lines = q.after(r"readonly property var exifLines\s*:")
    ok(lines and all(k in lines for k in ("e.Make", "e.Model", "e.LensModel", "e.FocalLength", "e.FNumber", "e.ExposureTime", "e.ISOSpeedRatings"))
       and "win.takenText" in lines and "win.factsLine" in lines, "Viewer: the drawer says what took it, through what, how, when, and the file")
    ok(q.has(r"property bool exifOpen\s*:\s*false") and q.has(r"readonly property string dimsText\s*:") and q.has(r"readonly property string factsLine\s*:"),
       "Viewer: the HUD's readings are the window's own")
    strip = q.obj("strip")
    ok(strip and q.has(r"function onIndexChanged\(\)\s*\{\s*strip\.positionViewAtIndex\(win\.index,\s*ListView\.Center\)", strip),
       "Viewer: the filmstrip still follows the picture (untouched by this pass)")
    return q


# ── things carry their own colour (the owner, Dec 23) ─────────────────────────────────────────────
def part_own_colour():
    """A kind of device (Hardware) and a kind of file (Reader's typeset covers) carry the colour the finished icon set
    gives them. Every colour named in the code must really be in the icon it is said to come from, every category must
    have one, the marks must be drawn through the one shared part, and a fault keeps the warning colour."""
    icons = os.path.join(REPO, "icons", "nyxus-4k", "scalable")
    hw, own = read("Hardware.qml"), read("hardware/HwOwn.js")
    m = re.search(r"var tones = \{(.*?)\n\};", own, re.S)
    tones = {}
    for fam, body in re.findall(r"(\w+):\s*\{([^}]*)\}", m.group(1) if m else ""):
        tones[fam] = [c.upper() for c in re.findall(r"#[0-9A-Fa-f]{6}", body)]
    source = {"violet": "devices/computer.svg", "blue": "devices/network-wired.svg", "rose": "devices/audio-speakers.svg",
              "green": "devices/battery.svg"}
    ok(sorted(tones) == sorted(source) and all(len(v) >= 2 for v in tones.values()), "own colour: Hardware names four families of the icon set", tones)
    if os.path.isdir(icons):
        stray = []
        for fam, cols in tones.items():
            svg = open(os.path.join(icons, source.get(fam, "x"))).read().upper() if os.path.exists(os.path.join(icons, source.get(fam, "x"))) else ""
            stray += [fam + " " + c for c in cols if c not in svg]
        ok(tones and not stray, "own colour: every colour Hardware names is one the icon set draws that thing with", stray)
        shelf = read("ReaderShelf.qml")
        fm = re.search(r"var files = \{([^}]*)\}", own)
        fam = dict(re.findall(r"(\w+):\s*\"(\w+)\"", fm.group(1) if fm else ""))
        sm = re.search(r"var silver = \{([^}]*)\}", own)
        kinds = dict(tones, silver=[c.upper() for c in re.findall(r"#[0-9A-Fa-f]{6}", sm.group(1) if sm else "")])
        kcols = kinds.get(fam.get("pdf"), []) + kinds.get(fam.get("txt"), [])
        pdf = open(os.path.join(icons, "mimetypes", "application-pdf.svg")).read().upper()
        txt = open(os.path.join(icons, "mimetypes", "text-x-generic.svg")).read().upper()
        ok(len(kcols) == 4 and all(c in pdf for c in kcols[:2]) and all(c in txt for c in kcols[2:])
           and re.search(r"function kindTone\(k\)\s*\{\s*var t = Own\.fileTone\(k\)", shelf) and fam.get("epub") and fam.get("md"),
           "own colour: a PDF and a text carry the colours of their icons on Reader's typeset covers", kcols)
    else:
        print("note  own colour: no icons/nyxus-4k beside this tree, the colours are not compared with the set")
    cats = re.search(r"readonly property var cats:\s*\[(.*?)\n    \]", hw, re.S)
    rows = re.findall(r"\{ id: \"(\w+)\"[^}]*?own: \"(\w+)\" \}", cats.group(1) if cats else "")
    want = {"audio": "rose", "net": "blue", "usb": "blue", "bluetooth": "blue", "power": "green", "storage": "violet", "cpu": "violet"}
    got = dict(rows)
    ok(len(rows) == 15 and all(f in tones for _, f in rows) and all(got.get(k) == v for k, v in want.items()),
       "own colour: each of the fifteen kinds of device has a colour of the set (sound rose, networks blue, power green)", rows)
    ok(re.search(r"function ownMark\(catId\)[^\n]*Own\.tone\(win\.catOf\(catId\)\.own[^\n]*FaceKit\.instAcc", hw)
       and re.search(r"function ownLight\(catId\)[^\n]*Theme\.mbA\(0\)", hw)
       and not re.search(r"#[0-9A-Fa-f]{6}\b", hw) and '"transparent"' not in hw,
       "own colour: a kind the table does not know keeps the page's plain mark and no light; the colours are written in one file, none in Hardware.qml")
    mark = read("hardware/HwOwnMark.qml")
    ok("RadialGradient" in mark and re.search(r"color:\s*om\.wrong\s*\?\s*om\.wrongColor\s*:\s*om\.mark", mark)
       and re.search(r"visible:\s*!om\.wrong\s*&&\s*om\.light\.a\s*>\s*0", mark)
       and not re.search(r"Behavior|Animation|Timer|#[0-9A-Fa-f]{6}", mark),
       "own colour: the mark is one shared part, still, with no colour of its own; a fault keeps the warning colour and puts the light out")
    users = {"hardware/HwCompRow.qml": r"mark:\s*cr\.win\.ownMark\(cr\.cat\.id\)", "hardware/HwListLine.qml": r"mark:\s*ll\.win\.ownMark\(ll\.own\)",
             "hardware/HwProps.qml": r"propsSheet\.win\.ownMark\(propsSheet\.win\.selDev\.cat\)"}
    missing = [f for f, pat in users.items() if "HwOwnMark {" not in read(f) or not re.search(pat, read(f))]
    ok(not missing and re.search(r"own:\s*modelData\.head\s*\?\s*modelData\.cat", read("hardware/HwDevices.qml"))
       and re.search(r"own:\s*modelData\.kind === \"dev\"", read("hardware/HwSearch.qml")),
       "own colour: Overview's kinds, the Devices heads, Search's devices and the Properties head draw it", missing)
    row = read("hardware/HwCompRow.qml")
    ok(re.search(r"readonly property bool roomy:\s*cr\.width\s*>=", row) and re.search(r"text:\s*cr\.roomy\s*\?\s*crNeed\.words\s*:\s*String\(cr\.bad\)", row)
       and re.search(r"visible:\s*cr\.bad > 0 && !cr\.roomy", row),
       "Hardware: a kind's name comes before the words beside it (a narrow row shows the warning sign and the number)")
    # under the stage a page is shorter: the Storage page gives a disk's card its lines and its button before it shares
    # the height 3 : 2 (measured at 1150 x 760: "Show in Devices" was cut, and is whole on the base)
    st = read("hardware/HwStorage.qml")
    ok(re.search(r"Layout\.minimumHeight:\s*diskRow\.fits\s*\?\s*diskRow\.need\s*:\s*0", st)
       and re.search(r"Layout\.minimumHeight:\s*diskRow\.fits\s*\?\s*Math\.ceil\(fsPanel\.needH\)\s*:\s*0", st)
       and re.search(r"readonly property bool fits:[^\n]*<=\s*hw\.height\s*-\s*stHead\.implicitHeight", st)
       and "needH" in read("hardware/HwPanel.qml"),
       "Hardware: the Storage page keeps a disk's button whole under the stage where the window has the height")
    # the Drivers page's kernel strip: a kernel with four flags has more chips than an 860 px window is wide (measured:
    # the last chip and the page's switch were pushed out of the window). The chips go on to a second line.
    drv = read("hardware/HwDrivers.qml")
    strip = drv[drv.find("// kernel strip"):]
    strip = strip[:strip.find("Kernel not tainted")]
    ok(re.search(r"\n    Flow \{\s*\n\s*Layout\.fillWidth:\s*true", strip) and "RowLayout" not in strip
       and "model: win.kern.taint" in strip,
       "Hardware: the Drivers page's kernel flags wrap onto a second line in a narrow window")
    shelf = read("ReaderShelf.qml")
    cov = shelf[shelf.find("component Cover"):]
    ok(cov.count("sh.kindTone(cov.book.kind)") >= 4 and "pic.status !== Image.Ready" in cov
       and not re.search(r"sh\.kindTone[^\n]*\n[^\n]*id: pic", cov),
       "own colour: a typeset cover carries its kind's colour in its rule, its format mark and a light at its foot")


def lines_of(q):
    return q.after(r"readonly property var exifLines\s*:")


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


def tsv(lang):
    out = {}
    with open(os.path.join(ROOT, "i18n", lang + ".tsv"), encoding="utf-8") as fh:
        for ln in fh:
            if "\t" in ln:
                k, v = ln.rstrip("\n").split("\t", 1)
                out[k] = v
    return out


def part_strings():
    # the words round 3 puts on the Graphics card are in the catalogue AND translated (the gate passes an empty one)
    hw = pot_ids("Hardware")
    for word in ("asleep", "%1 GPUs", "+%1 more"):
        ok(word in hw and all(tsv(lang).get(word, "").strip() for lang in ("es", "fr")),
           "strings: \"%s\" on the Graphics card is in the catalogue, in Spanish and in French" % word)
    icons = read("NyxIcons.js")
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
        ok(not missing, "strings: every string of %s is in the catalogue" % name, sorted(set(missing))[:8])
        ok(not re.search(r"\bqsTranslate\(", q.code) or name not in ("Hardware.qml", "Viewer.qml"),
           "strings: %s borrows no other file's catalogue entry" % name)
    used = {"Hardware.qml": ("chip", "display", "layers", "disk"), "Calculator.qml": ("check", "down"),
            "Viewer.qml": ("eye", "zoom", "sun", "clock", "layers")}
    for name, names in used.items():
        code = Qml(name).code
        gone = [n for n in names if not re.search(r"^\s*\"%s\"\s*:" % re.escape(n), icons, re.M)]
        unused = [n for n in names if '"%s"' % n not in code]
        ok(not gone and not unused, "icons: every sign %s names is drawn in the icon set" % name, (gone, unused))


def main():
    for name in FILES:
        ok(os.path.exists(os.path.join(ROOT, name)), "%s is in the tree" % name)
    if fails:
        return 1
    with tempfile.TemporaryDirectory() as tmp:
        part_lint(tmp)
        part_gates(tmp)
        part_personal(tmp)
        part_gpu_fixture(tmp)
    part_hardware()
    part_calculator()
    part_reader()
    part_viewer()
    part_own_colour()
    part_strings()
    print("\n%s: %d check(s) failed" % ("FAIL" if fails else "PASS", fails))
    return 1 if fails else 0


if __name__ == "__main__":
    sys.exit(main())
