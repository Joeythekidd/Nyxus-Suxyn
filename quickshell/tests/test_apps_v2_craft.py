#!/usr/bin/env python3
"""test_apps_v2_craft.py [TREE] [--regress]: the craft-v2 pass on Notes, Calendar, Files and Media.

  1. every QML file of the pass is whole: brackets close, ids are unique per component, no property is declared twice in one
     object, every import and every Theme token it names exists, a Behavior never hard-codes a time
  2. every .js file of the pass parses (node --check, without the QML-only `.pragma` line)
  3. what the new figures say: reading time, checklist progress, "2m ago", the caret's line, the divider, how full a day is,
     what is next, the type badges, the capacity steps, the quality pill, the sung line, the peak caps
  4. the house rules the pass must keep (Reduce motion, the dialog's own foot, the format keys)
  5. --regress: the existing notes / calendar / files / media tests, through scripts/run-tests.sh (its own sandbox, so it is
     asked for by hand and never from inside that runner)

Exit 0 = all pass. The checkers of part 1 are themselves checked on planted faults first."""
import json, os, re, subprocess, sys, tempfile

ARGS = [a for a in sys.argv[1:] if not a.startswith("--")]
ROOT = os.path.abspath(ARGS[0] if ARGS else os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
QML = ["Notes.qml", "NotesTasks.qml", "CalendarApp.qml", "MonthCalendar.qml", "Files.qml", "MediaHome.qml", "MediaNow.qml", "MediaViz.qml"]
JS = ["NotesModel.js", "CalendarAgenda.js"]
fails = 0


def ok(cond, what, extra=""):
    global fails
    if not cond:
        fails += 1
    print(("ok    " if cond else "FAIL  ") + what + ("" if cond or not extra else ": " + str(extra)[:600]))


def read(name):
    with open(os.path.join(ROOT, name), encoding="utf-8") as fh:
        return fh.read()


# ── reading QML ──────────────────────────────────────────────────────────────────────────────────
def blank(src):
    """The source with comments, strings and regex literals blanked (same length, same lines)."""
    out, i, n, last = list(src), 0, len(src), ""
    word = ""

    def wipe(a, b):
        for k in range(a, b):
            if out[k] != "\n":
                out[k] = " "
    while i < n:
        c = src[i]
        if src.startswith("//", i):
            j = src.find("\n", i)
            j = n if j < 0 else j
            wipe(i, j)
            i = j
            continue
        if src.startswith("/*", i):
            j = src.find("*/", i + 2)
            j = n if j < 0 else j + 2
            wipe(i, j)
            i = j
            continue
        if c in "\"'`":
            j = i + 1
            while j < n and src[j] != c:
                j += 2 if src[j] == "\\" else 1
            wipe(i + 1, min(j, n))
            i, last, word = j + 1, '"', ""
            continue
        if c == "/" and (last in "(,=:[!&|?{};+-*%<>~^" or last == "" or word in ("return", "typeof", "case")):
            j, cls = i + 1, False
            while j < n and src[j] != "\n" and (src[j] != "/" or cls):
                if src[j] == "\\":
                    j += 1
                elif src[j] == "[":
                    cls = True
                elif src[j] == "]":
                    cls = False
                j += 1
            wipe(i + 1, min(j, n))
            i, last, word = j + 1, '"', ""
            continue
        if not c.isspace():
            word = (word + c) if (c.isalnum() or c == "_") and (last.isalnum() or last == "_") and i and not src[i - 1].isspace() else c
            last = c
        i += 1
    return "".join(out)


def bracket_fault(code):
    pair, stack = {")": "(", "]": "[", "}": "{"}, []
    line = 1
    for c in code:
        if c == "\n":
            line += 1
        elif c in "([{":
            stack.append((c, line))
        elif c in pair:
            if not stack or stack[-1][0] != pair[c]:
                return "line %d: stray %s" % (line, c)
            stack.pop()
    return "line %d: %s never closes" % (stack[-1][1], stack[-1][0]) if stack else ""


PROP = re.compile(r"\b(?:default\s+|required\s+|readonly\s+)*property\s+(?:alias|[A-Za-z_][\w.]*(?:<[^>]*>)?)\s+([A-Za-z_]\w*)")
IDENT = re.compile(r"(?:^|[{;\n])\s*id\s*:\s*([a-z_]\w*)")
# a new component scope: ids are unique inside one
SCOPE = re.compile(r"(?:\bComponent|\bcomponent\s+\w+\s*:\s*[\w.]+|\b(?:delegate|sourceComponent|header|footer|highlight|section\.delegate)\s*:\s*(?:\w+\s*:\s*)?[\w.]+|\b(?:Repeater|Instantiator|Variants|LazyLoader)\b[^{}]*)\s*$")


OBJECT = re.compile(r"(?:^|[\s:.;{}])[A-Z]\w*(?:\s+on\s+[\w.]+)?\s*$")        # `Type {` / `Behavior on x {`


def structure_faults(code):
    """ids used twice in one component scope, and properties declared twice in one object."""
    out, stack = [], [{"props": {}, "ids": {}, "qml": True}]
    pos = 0
    for m in re.finditer(r"[{}]", code):
        seg, line = code[pos:m.start()], code.count("\n", 0, m.start()) + 1
        for p in PROP.findall(seg):
            if p in stack[-1]["props"]:
                out.append("line %d: property %s declared twice in one object" % (line, p))
            stack[-1]["props"][p] = 1
        for d in IDENT.findall("{" + seg) if stack[-1]["qml"] else []:      # `{ id: x }` in script is just a key
            if d in stack[-1]["ids"]:
                out.append("line %d: id %s used twice in one component" % (line, d))
            stack[-1]["ids"][d] = 1
        if m.group() == "{":
            stack.append({"props": {}, "ids": {} if SCOPE.search(seg) else stack[-1]["ids"], "qml": bool(OBJECT.search(seg))})
        elif len(stack) > 1:
            stack.pop()
        pos = m.end()
    return out


def missing_imports(src):
    out = []
    for m in re.finditer(r'^import\s+(?:"([^"]+)"|([A-Za-z][\w.]*))(.*)$', src, re.M):
        if m.group(1):
            if not os.path.exists(os.path.join(ROOT, m.group(1))):
                out.append(m.group(1))
            elif m.group(1).endswith(".js") and not re.search(r"\bas\s+[A-Z]\w*", m.group(3)):
                out.append(m.group(1) + " (no `as Name`)")
    # what the pass itself relies on: a type of a module needs that module
    code = blank(src)
    for typ, mod in (("MultiEffect", "QtQuick.Effects"), ("ShapePath", "QtQuick.Shapes"), ("RowLayout", "QtQuick.Layouts")):
        if re.search(r"\b%s\s*\{" % typ, code) and not re.search(r"^import\s+%s\b" % re.escape(mod), src, re.M):
            out.append("%s used without import %s" % (typ, mod))
    for alias in set(re.findall(r'^import\s+"[^"]+\.js"\s+as\s+(\w+)', src, re.M)):
        if not re.search(r"\b%s\." % alias, code):
            out.append("import as %s is never used" % alias)
    return out


THEME = read("Theme.qml")
TOKENS = set(PROP.findall(blank(THEME))) | set(re.findall(r"\bfunction\s+(\w+)", THEME)) | set(re.findall(r"\bsignal\s+(\w+)", THEME))


def unknown_tokens(code):
    return sorted({t for t in re.findall(r"(?<![\w.])Theme\.(\w+)", code) if t not in TOKENS and not t.endswith("Changed")})


def hard_times(code):
    return [ln.strip() for ln in code.split("\n") if re.search(r"\bBehavior\s+on\b", ln) and re.search(r"duration\s*:\s*\d", ln)]


def part_structure():
    print("== 1. the QML files are whole")
    good = 'import QtQuick\nItem { id: a; property int x: 1\n  function f(s) { return s.replace(/[{"]/g, "}"); } // {\n  Component { Item { id: a2; property int x: 2 } } }\n'
    ok(bracket_fault(blank(good)) == "" and structure_faults(blank(good)) == [], "self-check: a sound file is sound", (bracket_fault(blank(good)), structure_faults(blank(good))))
    ok(bracket_fault(blank(good.rstrip()[:-1])) != "", "self-check: a missing brace is seen")
    ok(bracket_fault(blank(good.replace("return s", "return (s"))) != "", "self-check: a missing bracket is seen")
    ok(len(structure_faults(blank(good.replace("property int x: 1", "property int x: 1; property real x: 2")))) == 1, "self-check: a property declared twice is seen")
    ok(len(structure_faults("Item { id: a; Item { id: a } }")) == 1, "self-check: an id used twice is seen")
    ok(unknown_tokens("color: Theme.noSuchToken") == ["noSuchToken"], "self-check: an unknown Theme token is seen")
    ok(len(hard_times("Behavior on x { NumberAnimation { duration: 120 } }")) == 1, "self-check: a hard-coded time is seen")
    for f in QML:
        src = read(f)
        code = blank(src)
        ok(bracket_fault(code) == "", f + ": brackets close", bracket_fault(code))
        ok(not structure_faults(code), f + ": ids and properties are declared once", structure_faults(code))
        ok(not missing_imports(src), f + ": imports", missing_imports(src))
        ok(not unknown_tokens(code), f + ": every Theme token exists", unknown_tokens(code))
        ok(not hard_times(code), f + ": every Behavior takes its time from the Theme (Reduce motion works)", hard_times(code))


# ── running the logic ────────────────────────────────────────────────────────────────────────────
def node(js, *args):
    return subprocess.run(["node", *args, "-"] if not args else ["node", *args], input=js if not args else None, capture_output=True, text=True, timeout=60)


def part_parse():
    print("== 2. the .js files parse")
    with tempfile.TemporaryDirectory() as d:
        for f in JS:
            src = read(f)
            ok(src.startswith(".pragma library"), f + ": still a shared library")
            p = os.path.join(d, f)
            with open(p, "w", encoding="utf-8") as fh:
                fh.write(re.sub(r"^\.(pragma|import)\b.*$", "", src, flags=re.M))
            r = node("", "--check", p)
            ok(r.returncode == 0, f + ": node --check", r.stderr)


def fn(src, name):
    """One function out of a QML file, by its brackets."""
    code = blank(src)
    m = re.search(r"\bfunction\s+%s\s*\(" % name, code)
    if not m:
        raise SystemExit("FAIL  no function " + name)
    return src[m.start():close(code, code.index("{", m.start()))]


def close(code, i):
    depth = 0
    for k in range(i, len(code)):
        depth += {"{": 1, "}": -1}.get(code[k], 0)
        if depth == 0:
            return k + 1
    raise SystemExit("FAIL  block never closes")


CASES = r"""
let bad = 0;
function eq(got, want, what) {
    const g = JSON.stringify(got), w = JSON.stringify(want);
    if (g !== w) bad++;
    console.log((g === w ? "ok    " : "FAIL  ") + what + (g === w ? "" : ": got " + g + ", want " + w));
}
const near = (a, b) => Math.abs(a - b) < 1e-9;

// ── Notes ──
eq([0, 7, 999, 1000, 12480, 1234567].map(N.grouped), ["0", "7", "999", "1,000", "12,480", "1,234,567"], "notes: figures are grouped");
eq([0, 1, 220, 550, 13200, 14300].map(N.readText), ["0 min", "1 min", "1 min", "3 min", "1 h", "1 h 5 min"], "notes: reading time");
eq([1, 109, 331, 2000].every(w => { const s = N.statsOf(Array(w).fill("word").join(" ")); return N.readText(s.words) === s.readMin + " min"; }), true, "notes: reading time agrees with statsOf");
eq(N.progressOf(2, 3), { done: 3, total: 5, frac: 0.6, complete: false, ratio: "3/5" }, "notes: checklist 3/5");
eq(N.progressOf(0, 4).complete, true, "notes: a finished checklist is complete");
eq(N.progressOf(0, 0), { done: 0, total: 0, frac: 0, complete: false, ratio: "" }, "notes: no checklist says nothing");
const T = 1.8e12, ago = s => N.agoOf(T / 1000 - s, T);
eq([ago(5), ago(59), ago(60), ago(120), ago(3599), ago(3600), ago(86399), ago(86400), ago(8 * 86400)],
   [{k:"now",n:0},{k:"now",n:0},{k:"m",n:1},{k:"m",n:2},{k:"m",n:59},{k:"h",n:1},{k:"h",n:23},{k:"d",n:1},{k:"date",n:0}], "notes: how long ago, at every edge");
eq(ago(-500), { k: "now", n: 0 }, "notes: a file from the future is just now");
eq(["# T", "- [ ] a", "- [x] a", "- a", "1. a", "> q", "---", "```js", "plain", ""].map(N.lineKindOf), ["h", "task", "task", "li", "li", "quote", "hr", "code", "", ""], "notes: the caret's line");
function put(t, p) { const d = N.dividerAt(t, p), out = t.slice(0, d.at) + d.insert + t.slice(d.at + d.remove); return [out, d.caret >= 0 && d.caret <= out.length]; }
for (const [t, p] of [["", 0], ["a", 1], ["a\nb", 0], ["a\n\nb", 2], ["a\nb\nc", 3], ["a\n", 2], ["\n\n", 1]]) {
    const [out, inside] = put(t, p), L = out.split("\n"), i = L.indexOf("---");
    eq([i >= 0, i <= 0 || L[i - 1].trim() === "", i + 1 >= L.length || L[i + 1].trim() === "", inside, out.replace(/---/, "").replace(/\s/g, "")],
       [true, true, true, true, t.replace(/\s/g, "")], "notes: a divider in " + JSON.stringify(t) + " at " + p + " stands alone and keeps the words");
}

// ── Calendar ──
eq([0, 1, 2, 3, 4, 5, 6, 40, -1, undefined].map(C.loadLevel), [0, 1, 2, 2, 3, 3, 4, 4, 0, 0], "calendar: how full a day is, in four steps");
const at = (h, m, d) => new Date(2026, 5, d || 10, h, m).getTime();
const ev = (id, s, e, more) => Object.assign({ id, iso: "2026-06-10", start: s, endTime: e, allDay: false }, more || {});
eq([near(C.dayFrac(at(0, 0)), 0), near(C.dayFrac(at(12, 0)), 0.5), near(C.dayFrac(at(18, 0)), 0.75)], [true, true, true], "calendar: the needle's place in the day");
const day = [ev("a", "09:00", "10:00"), ev("b", "11:00", "12:00"), ev("c", "", "", { allDay: true })];
let u = C.nextUp(day, at(10, 18));
eq([u.ev.id, u.state, u.mins, near(u.frac, 1 - 42 / 60)], ["b", "next", 42, true], "calendar: next in 42 min");
u = C.nextUp(day, at(9, 15));
eq([u.ev.id, u.state, u.mins, near(u.frac, 0.25)], ["a", "now", 45, true], "calendar: what is running wins, with what is left of it");
eq(C.nextUp(day, at(12, 0)), null, "calendar: nothing left today, nothing claimed");
eq(C.nextUp([ev("d", "08:00", "09:00", { iso: "2026-06-11" })], at(23, 0)).mins, 540, "calendar: tomorrow counts through midnight");
eq(C.nextUp([ev("x", "11:00", "12:00", { done: true })], at(10, 0)), null, "calendar: a done entry is not next");
eq([C.stateOf(day[0], at(10, 0)), C.stateOf(day[0], at(9, 0)), C.stateOf(day[1], at(9, 0)), C.stateOf(day[2], at(9, 0)), C.stateOf(day[0], at(9, 0, 11))], ["past", "now", "later", "allday", "past"], "calendar: an entry against the clock");
const st = C.dayStrip([ev("a", "09:00", "10:00"), ev("b", "09:30", "11:00"), ev("c", "15:00", "16:00"), ev("d", "", "", { allDay: true })]);
eq([st.blocks.length, st.booked, near(st.blocks[0].a, 9 / 24), near(st.blocks[0].b, 11 / 24)], [2, 180, true, true], "calendar: overlapping entries are booked once");
eq(C.dayStrip([]), { blocks: [], booked: 0 }, "calendar: an empty day has no blocks");

// ── Files ──
const B = (t, dir) => typeBadge({ type: t, dir: !!dir });
eq(["flac", "mp4", "pdf", "py", "qml", "iso", "jpeg", "yml", "7z"].map(t => B(t)), ["FLAC", "MP4", "PDF", "PY", "QML", "ISO", "JPG", "YAML", "7Z"], "files: type badges");
eq([B("", false), B("flac", true), B("a very long one"), typeBadge(null)], ["", "", "", ""], "files: no badge where there is no type");
eq(folderStats([{ type: "png", size: 10, kind: "image" }, { type: "flac", size: 5, kind: "audio" }, { type: "FLAC", size: 5, kind: "audio" }, { dir: true, size: 999, type: "" }, { type: "", size: 1 }]),
   { files: 4, bytes: 21, types: [{ t: "FLAC", n: 2, kind: "audio" }, { t: "PNG", n: 1, kind: "image" }] }, "files: what a folder holds, the commonest type first, folders not counted");
eq(folderStats(undefined), { files: 0, bytes: 0, types: [] }, "files: nothing read yet");
eq([0, 0.74, 0.75, 0.89, 0.9, 1].map(capLevel), [0, 0, 1, 1, 2, 2], "files: the capacity light turns at 75 and 90 per cent");
body = { forceActiveFocus() {} };
const pane = { shown: [{ path: "/a", type: "py" }, { path: "/b", type: "qml" }, { path: "/c", type: "py" }], sel: {}, get selPaths() { return Object.keys(this.sel); } };
win.selectType(pane, "PY");
eq([pane.selPaths, pane.cursorIdx], [["/a", "/c"], 0], "files: a badge selects every file of its type");
win.selectType(pane, "PY");
eq(pane.selPaths, [], "files: the same badge again lets go");

// ── Media ──
const Q = (t, i) => { const q = qualityOf(t, i); return q.label + (q.note ? " · " + q.note : "") + " " + q.tier; };
eq(Q({ format: "flac", bits: 16, rate: 44100 }), "FLAC · Lossless 2", "media: FLAC · Lossless");
eq([Q({ format: "flac", bits: 24, rate: 48000 }), Q({ format: "wav", bits: 16, rate: 96000 })], ["FLAC · Hi-Res 3", "WAV · Hi-Res 3"], "media: better than a CD is Hi-Res");
eq([Q({ format: "opus" }), Q({ format: "mp3" }), Q({ format: "mp3" }, { audio: { bitrate: 320000 } })], ["OPUS 1", "MP3 1", "MP3 · 320 kbps 1"], "media: OPUS, MP3, and the bit rate once it is known");
eq([Q({ format: "m4a" }), Q({ format: "m4a", bits: 16, rate: 44100 }, { audio: { codec: "ALAC (Apple Lossless Audio Codec)" } })], ["AAC 1", "ALAC · Lossless 2"], "media: what is inside an .m4a decides");
eq([Q(null), Q({ format: "mp3", stream: true }), Q({})], [" 0", " 0", " 0"], "media: nothing is claimed for a stream or an unknown type");
eq([needsLook({ format: "mp3" }), needsLook({ format: "flac" }), needsLook(null)], [true, false, false], "media: only a lossy file is looked into");
const rows = [[5, "one"], [20, "two"], [40, ""], [60, "four"]];
eq([0, 5, 19.9, 20, 45, 999].map(s => lineAt(rows, s)), ["", "one", "one", "two", "", "four"], "media: the line sung under the pointer");

// the peak caps: held, then falling faster and faster, never under their bar, and at rest in silence
Object.assign(viz, { barCount: 4, intensity: 1, _lvl: [], _peak: [], _settled: false, live: true });
Beat.spectrum = [1, 1, 1, 1];
for (let i = 0; i < 30; i++) tick();
const top = viz._peak[0];
eq(top > 0.95, true, "viz: a loud frame lifts the cap");
Beat.spectrum = [0.05, 0.05, 0.05, 0.05];
let p = [];
for (let i = 0; i < 200; i++) { tick(); p.push([viz._peak[0], viz._lvl[0]]); }
eq(p.slice(0, viz._holdTicks).every(x => x[0] === top), true, "viz: the cap holds before it falls");
const drops = p.slice(1).map((x, i) => p[i][0] - x[0]).filter(d => d > 0);
eq([drops[5] > drops[0], drops[10] > drops[5], Math.max(...drops) <= viz._dropMax + 1e-9], [true, true, true], "viz: it falls faster and faster, up to a limit");
eq(p.every(x => x[0] >= x[1] - 1e-9), true, "viz: a cap is never under its bar");
viz.live = false;
let n = 0;
while (!viz._settled && n++ < 600) tick();
eq([viz._settled, Math.max(...viz._peak) < 0.004], [true, true], "viz: silence comes to rest, and the clock can stop");
process.exit(bad ? 1 : 0);
"""


def part_logic():
    print("== 3. what the figures say")
    lib = lambda f, names: "(function () {%s\nreturn {%s}; })()" % (re.sub(r"^\.(pragma|import)\b.*$", "", read(f), flags=re.M), ", ".join(names))
    files, now, viz = read("Files.qml"), read("MediaNow.qml"), read("MediaViz.qml")
    code = blank(viz)
    a = code.index("onTriggered:")
    b = code.index("{", a)
    nums = dict(re.findall(r"property\s+(?:real|int)\s+(_attack|_release|_holdTicks|_gravity|_dropMax):\s*([\d.]+)", viz))
    ok(len(nums) == 5, "the visualiser's constants are where the test reads them", nums)
    js = "\n".join([
        "const N = " + lib("NotesModel.js", ["grouped", "readText", "progressOf", "agoOf", "lineKindOf", "dividerAt", "statsOf"]) + ";",
        "const C = " + lib("CalendarAgenda.js", ["loadLevel", "dayFrac", "nextUp", "stateOf", "dayStrip"]) + ";",
        "var body;",
        *[fn(files, n) for n in ("typeBadge", "folderStats", "capLevel", "selectType")],
        "const win = { typeBadge, selectType };",
        *[fn(now, n) for n in ("needsLook", "qualityOf", "lineAt")],
        "const Beat = {}, viz = Object.assign(%s, { _hold: [], _drop: [] });" % json.dumps({k: float(v) for k, v in nums.items()}),
        "function tick() " + viz[b:close(code, b)],
        CASES])
    r = node(js)
    sys.stdout.write(r.stdout)
    ok(r.returncode == 0, "every figure is right", r.stderr or "see the FAIL lines above")


def part_rules():
    print("== 4. the pass keeps the house rules")
    viz, now = read("MediaViz.qml"), read("MediaNow.qml")
    ok(re.search(r"property bool live:\s*!Theme\.stillMotion", viz), "the visualiser rests under Reduce motion")
    ok(re.search(r"onPlayingChanged:.*!Theme\.stillMotion", now), "the play pulse is off under Reduce motion")
    for f in QML:
        ok(not re.search(r"Rich(Text|text)\b.*(track|title|artist)", blank(read(f))), f + ": no name is drawn as rich text")
    notes = read("Notes.qml")
    for act in ("Heading", "Bold", "Checklist", "Code", "Quote", "Divider"):
        ok(re.search(r'qsTr\("[^"]*%s' % act, notes, re.I), "the format pills offer " + act)
    files = read("Files.qml")
    ok(re.search(r"id:\s*foot\b[^}]*visible:\s*!win\.pickMode", blank(files), re.S), "an Open / Save dialog keeps its own foot")


def part_regress():
    print("== 5. the existing notes / calendar / files / media tests")
    listed = re.findall(r"^'(test_(?:notes|calendar|files|media)[^|']*)\|", read("scripts/run-tests.sh"), re.M)
    there = [f for f in os.listdir(os.path.join(ROOT, "tests")) if re.match(r"test_(notes|calendar|files|media)", f)]
    ok(sorted(set(listed)) == sorted(there), "every one of them is in the runner's manifest", set(there) ^ set(listed))
    names = sorted(set(listed))
    r = subprocess.run(["bash", os.path.join(ROOT, "scripts/run-tests.sh"), "--only", ",".join(names), ROOT], capture_output=True, text=True, timeout=1500)
    ran = re.search(r"pass (\d+), fail (\d+)", r.stdout)
    ok(bool(ran) and (int(ran.group(1)), int(ran.group(2))) == (len(names), 0), "all %d pass: %s" % (len(names), ", ".join(names)), (r.stdout + r.stderr)[-900:])


part_structure()
part_parse()
part_logic()
part_rules()
if "--regress" in sys.argv:
    part_regress()
print("test_apps_v2_craft: " + ("%d FAILED" % fails if fails else "PASS"))
sys.exit(1 if fails else 0)
