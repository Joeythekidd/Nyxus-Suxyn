#!/usr/bin/env python3
"""test_fable_centerpiece_pim.py [TREE]: the centerpiece pass on Mail, Notes and Calendar.

  1. the four QML files of the pass are whole: brackets close, Qt's own qmllint finds no error and nothing above what the
     tree's lint baseline already allowed for each file, every Theme token they name exists, and no part of the centerpiece
     hard-codes an animation's time or runs one under Reduce motion
  2. the look's gates hold for them: check-corners, check-one-surface, check-scale and check-plaintext name none of the four
     files, and check-contrast passes
  3. Mail's Delete is still decided for each account's folder on its own: the real functions out of Mail.qml are run on a
     selection of two accounts, and the old fault (one answer taken from the first message) is caught when planted
  4. the centerpiece is there and wired: Mail's message stage, sender crest, attachment chips, row light, unread beat, empty
     list and welcome card; Notes' focus bar, note cards and fresh-notebook stage; Calendar's hero date, today ring, day
     rings, category dots and agenda cards
  5. the words of the centerpiece are ones the catalogue already carries: the pass adds nothing to translate

Exit 0 = all pass. The checkers are themselves checked on planted faults first. It reads the tree and writes nothing into it."""
import json, os, re, shutil, subprocess, sys, tempfile

ARGS = [a for a in sys.argv[1:] if not a.startswith("--")]
ROOT = os.path.abspath(ARGS[0] if ARGS else os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
QML = ["Mail.qml", "Notes.qml", "CalendarApp.qml", "CalAgenda.qml"]
fails = 0


def ok(cond, what, extra=""):
    global fails
    if not cond:
        fails += 1
    print(("ok    " if cond else "FAIL  ") + what + ("" if cond or not extra else ": " + str(extra)[:700]))


def read(name):
    with open(os.path.join(ROOT, name), encoding="utf-8") as fh:
        return fh.read()


# ══ reading QML ══════════════════════════════════════════════════════════════════════════════════════════════════
LEX = re.compile(r'''(//[^\n]*|/\*.*?\*/)|("(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*'|`(?:\\.|[^`\\])*`)|((?:[(,=:\[!&|?{};+\-*%<>~^]|\breturn)\s*)(/(?![/*])(?:\\.|\[(?:\\.|[^\]\\\n])*\]|[^/\\\n\[])+/)''', re.S)
PROP = re.compile(r"\b(?:default\s+|required\s+|readonly\s+)*property\s+(?:alias|[A-Za-z_][\w.]*(?:<[^>]*>)?)\s+([A-Za-z_]\w*)")


def blank(src):
    """The source with comments, strings and regular expressions blanked: same length, same lines."""
    gone = lambda s: re.sub(r"[^\n]", " ", s)
    return LEX.sub(lambda m: gone(m[1]) if m[1] else m[2][0] + gone(m[2][1:-1]) + m[2][0] if m[2] else m[3] + gone(m[4]), src)


def close(code, i):
    """Where the bracket opened at `i` is closed (0 when it never is)."""
    depth = 0
    for k in range(i, len(code)):
        depth += {"{": 1, "}": -1}.get(code[k], 0)
        if depth == 0:
            return k + 1
    return 0


class Doc:
    """One QML file: its text, the same text with words blanked, and the ways to cut a part out of it."""

    def __init__(self, name, src=None):
        self.name = name
        self.src = read(name) if src is None else src
        self.code = blank(self.src)

    def around(self, pos):
        """The object that holds the place `pos`: from its opening bracket to its close."""
        depth, i = 0, pos
        while i > 0:
            i -= 1
            if self.code[i] == "}":
                depth += 1
            elif self.code[i] == "{":
                if depth == 0:
                    end = close(self.code, i)
                    return self.src[i:end] if end else ""
                depth -= 1
        return ""

    def opened(self, pos):
        """Where the object that holds the place `pos` opens (-1: none)."""
        depth, i = 0, pos
        while i > 0:
            i -= 1
            if self.code[i] == "}":
                depth += 1
            elif self.code[i] == "{":
                if depth == 0:
                    return i
                depth -= 1
        return -1

    def block(self, ident):
        """The object that carries `id: ident`."""
        m = re.search(r"\bid\s*:\s*%s\b" % re.escape(ident), self.code)
        return self.around(m.start()) if m else ""

    def outer(self, ident):
        """The object that the one carrying `id: ident` sits in."""
        m = re.search(r"\bid\s*:\s*%s\b" % re.escape(ident), self.code)
        at = self.opened(m.start()) if m else -1
        return self.around(at) if at > 0 else ""

    def holding(self, words):
        """The object that holds the first place the code reads `words` (a regular expression over the blanked text)."""
        m = re.search(words, self.code)
        return self.around(m.start()) if m else ""

    def part(self, name):
        """An inline `component Name: Type { … }`."""
        m = re.search(r"\bcomponent\s+%s\s*:\s*\w+\s*\{" % re.escape(name), self.code)
        end = close(self.code, m.end() - 1) if m else 0
        return self.src[m.start():end] if end else ""

    def fn(self, name):
        """A function declared on the window itself, as text."""
        m = re.search(r"^    function %s\s*\(" % re.escape(name), self.code, re.M)
        if not m:
            return ""
        end = close(self.code, self.code.index("{", m.end()))
        return self.src[m.start():end].strip() if end else ""

    def declared(self):
        return set(PROP.findall(self.code)) | set(re.findall(r"\b(?:function|signal)\s+(\w+)", self.code))


def has(text, pattern):
    return re.search(pattern, text, re.S) is not None


def tokens():
    theme = read("Theme.qml")
    return set(PROP.findall(blank(theme))) | set(re.findall(r"\b(?:function|signal)\s+(\w+)", theme))


def unknown_tokens(code, known):
    return sorted({t for t in re.findall(r"(?<![\w.])Theme\.(\w+)", code) if t not in known and not t.endswith("Changed")})


def hard_times(text):
    """Animations whose time is a number instead of a Theme.dur* token."""
    return [ln.strip()[:120] for ln in blank(text).split("\n") if re.search(r"\bduration\s*:\s*\d", ln)]


def endless(text):
    """Animations that never stop: the look keeps none at rest."""
    return [ln.strip()[:120] for ln in blank(text).split("\n") if re.search(r"\bloops\s*:\s*(?:Animation\.Infinite|-1)", ln)]


# ══ 1. the files are whole ═══════════════════════════════════════════════════════════════════════════════════════
# What qmllint already said about each file before this pass (the tree's own count, scripts/lint-baseline/qml.txt of the
# repository): old habits that are not this pass's to settle. The pass may not add one, and anything else is a fault.
ALLOWED = {
    "Mail.qml": {"Quick.layout-positioning": 2, "missing-property": 12, "unqualified": 6},
    "Notes.qml": {"missing-property": 5},
    "CalendarApp.qml": {"comma": 2, "missing-property": 1, "property-override": 2, "unqualified": 10},
    "CalAgenda.qml": {},
}
HABIT = {"block-scope-var-declaration"}      # `var` in a block: the whole tree's habit, never counted by the lint gate
BROKEN = {"syntax", "import", "duplicated-name", "duplicate-property-binding"}     # qmllint calls these warnings too, but such a file does not load


def lint(files, folder):
    """{file: (errors, {kind: count})} from Qt's qmllint, or None where it is not installed."""
    tool = next((c for c in ("/usr/lib/qt6/bin/qmllint", "/usr/lib64/qt6/bin/qmllint", shutil.which("qmllint6"), shutil.which("qmllint")) if c and os.path.exists(c)), None)
    if not tool:
        return None
    r = subprocess.run([tool, "-I", ROOT, "--json", "-", *files], cwd=folder, capture_output=True, text=True, timeout=170)
    out = {}
    for f in json.loads(r.stdout)["files"]:
        name = os.path.relpath(os.path.join(folder, f["filename"]), folder)
        errors, kinds = [], {}
        for w in f["warnings"]:
            if w["type"] == "info" or w.get("id") in HABIT:
                continue
            if w["type"] != "warning" or w.get("id") in BROKEN:
                errors.append("line %s: %s" % (w.get("line"), w["message"].split("\n")[0]))
            kinds[w.get("id") or "?"] = kinds.get(w.get("id") or "?", 0) + 1
        out[name] = (errors, kinds)
    return out


def above(kinds, allowed):
    return sorted("%s %d > %d" % (k, n, allowed.get(k, 0)) for k, n in kinds.items() if n > allowed.get(k, 0))


def centerpiece(doc):
    """Every part of a file that this pass drew, as {name: text}."""
    cut = {
        "Mail.qml": lambda d: {"PlumPool": d.part("PlumPool"), "Crest": d.part("Crest"), "Emblem": d.part("Emblem"), "rowLight": d.block("rowLight"), "beat": d.block("beat"),
                               "listEmblem": d.block("listEmblem"), "welcome": d.block("welcome"), "subjRule": d.block("subjRule"), "chip": d.block("chip")},
        "Notes.qml": lambda d: {"focusBar": d.block("focusBar"), "cardLight": d.block("cardLight"), "blankStage": d.block("blankStage")},
        "CalendarApp.qml": lambda d: {"todayRing": d.block("todayRing"), "dayRing": d.holding(r"readonly property bool keyed\b"), "catDot": d.block("catDot"), "heroDate": d.block("heroDate")},
        "CalAgenda.qml": lambda d: {"cardLight": d.block("cardLight"), "row": d.block("row")},
    }
    return cut[doc.name](doc)


def part_whole(docs):
    print("== 1. the QML files of the pass are whole")
    known = tokens()
    good = 'import QtQuick\nItem { id: a; property int x2: 1\n  function f(s) { return s.replace(/[{"]/g, "}"); } // {\n}\n'
    ok(blank(good).count("{") == blank(good).count("}") == 2 and len(blank(good)) == len(good), "self-check: brackets in words are not brackets", blank(good))
    ok(unknown_tokens("color: Theme.noSuchToken", known) == ["noSuchToken"], "self-check: an unknown Theme token is seen")
    ok(len(hard_times("NumberAnimation { duration: 120 }")) == 1 and not hard_times("NumberAnimation { duration: Theme.durBase }"), "self-check: a hard-coded time is seen")
    ok(len(endless("SequentialAnimation { loops: Animation.Infinite }")) == 1 and not endless("ParallelAnimation { loops: 3 }"), "self-check: an animation that never stops is seen")
    probe = Doc("Probe.qml", 'Item {\n  Item { id: one; property string s: "}"; Text { id: two } }\n  component Pool: Rectangle { radius: 4 }\n    function go(a) { return { k: a }; }\n}\n')
    ok(probe.block("one").startswith("{ id: one") and probe.block("one").endswith("Text { id: two } }") and probe.block("two") == "{ id: two }" and probe.block("none") == "",
       "self-check: a part is cut out by its id, whole", (probe.block("one"), probe.block("two")))
    ok(probe.outer("two").startswith("{ id: one") and probe.outer("one").startswith("{\n  Item { id: one") and probe.outer("none") == "", "self-check: and so is the object it sits in", (probe.outer("two"), probe.outer("one")))
    ok(probe.part("Pool") == "component Pool: Rectangle { radius: 4 }" and probe.fn("go") == "function go(a) { return { k: a }; }", "self-check: an inline component and a function are cut out whole", (probe.part("Pool"), probe.fn("go")))
    ok(above({"unqualified": 7, "comma": 1}, {"unqualified": 6, "comma": 2}) == ["unqualified 7 > 6"] and above({"new-kind": 1}, {}) == ["new-kind 1 > 0"], "self-check: one finding more than a file was allowed is seen")
    with tempfile.TemporaryDirectory() as d:
        for name, text in (("Whole.qml", good), ("Open.qml", good.rstrip()[:-1]), ("Twice.qml", good.replace("x2: 1", "x2: 1; property int x2: 2")), ("Alien.qml", good.replace("Item {", "Itme {"))):
            with open(os.path.join(d, name), "w", encoding="utf-8") as f:
                f.write(text)
        seen = lint(["Whole.qml", "Open.qml", "Twice.qml", "Alien.qml"], d)
    rows = None
    if seen is None:
        print("note  qmllint is not installed here: syntax is only checked by its brackets")
    else:
        ok([bool(seen[n][0] or seen[n][1]) for n in ("Whole.qml", "Open.qml", "Twice.qml", "Alien.qml")] == [False, True, True, True],
           "self-check: qmllint sees a missing bracket, a property declared twice and an unknown type", seen)
        ok([bool(seen[n][0]) for n in ("Whole.qml", "Open.qml", "Twice.qml", "Alien.qml")] == [False, True, True, True], "self-check: a file that would not load counts as an error, whatever qmllint calls it", seen)
        rows = lint(QML, ROOT)
    for doc in docs:
        f = doc.name
        ok(all(doc.code.count(a) == doc.code.count(b) for a, b in ("{}", "()", "[]")), f + ": brackets close")
        if rows is not None:
            errors, kinds = rows.get(f, (["not linted"], {}))
            ok(errors == [], f + ": qmllint reports 0 errors", errors)
            ok(not above(kinds, ALLOWED[f]), f + ": qmllint finds nothing above what the file was already allowed", above(kinds, ALLOWED[f]))
        ok(not unknown_tokens(doc.code, known), f + ": every Theme token exists", unknown_tokens(doc.code, known))
        parts = centerpiece(doc)
        ok(all(parts.values()), f + ": every part of the centerpiece is found (%s)" % ", ".join(sorted(parts)), [k for k, v in parts.items() if not v])
        mine = "\n".join(parts.values())
        ok(not hard_times(mine), f + ": the centerpiece takes every animation's time from the Theme", hard_times(mine))
        ok(not endless(mine), f + ": the centerpiece keeps no animation running at rest", endless(mine))


# ══ 2. the look's gates ══════════════════════════════════════════════════════════════════════════════════════════
def named(out, word):
    """The files a ratchet gate's output names as over their allowance (`WORD  File.qml: kind 3 > 2 allowed`)."""
    return sorted(set(re.findall(r"^%s\s+(\S+?):\s+\S+ \d+ > \d+ allowed" % re.escape(word), out, re.M)))


def gate(script):
    r = subprocess.run([sys.executable, os.path.join(ROOT, "scripts", script), ROOT], capture_output=True, text=True, timeout=280)
    return r.returncode, r.stdout + r.stderr


def part_gates():
    print("== 2. the look's gates hold for the four files")
    ok(named("SCALE  Mail.qml: gap 3 > 2 allowed\n         line 9  spacing: 5\n   scale: gap 1 (baseline 1)\n", "SCALE") == ["Mail.qml"]
       and named("   scale: gap 1 (baseline 1), type 0 (baseline 0)\n", "SCALE") == [], "self-check: a file over its allowance is read out of a gate's words")
    for script, word in (("check-corners.py", "CORNERS"), ("check-one-surface.py", "ONE-SURFACE"), ("check-scale.py", "SCALE")):
        rc, out = gate(script)
        over = named(out, word)
        ok(rc in (0, 1) and (rc == 0 or over), script + ": ran and gave its verdict", out[-400:])
        ok(not [f for f in over if f in QML], script + ": none of the four files is over its allowance", [f for f in over if f in QML])
        if rc:      # red for a file of another pass: said out loud, and not this test's to judge
            print("note  %s is red in this tree for a file outside the pass: %s" % (script, ", ".join(over)))
    rc, out = gate("check-plaintext.py")
    mine = [ln.strip()[:160] for ln in out.split("\n") if re.match(r"\s+(%s):\d+:" % "|".join(re.escape(f) for f in QML), ln)]
    ok(not mine, "check-plaintext.py: every outside word in the four files is drawn as plain text", mine)
    ok(has(out, r"findings: \d+"), "check-plaintext.py: ran and gave its verdict", out[-300:])
    rc, out = gate("check-contrast.py")
    ok(rc == 0, "check-contrast.py: the readability floor holds", out[-400:])


# ══ 3. Delete is decided for each account's folder on its own ════════════════════════════════════════════════════
HARNESS = r"""
String.prototype.arg = function (v) {
    var low = null, m, re = /%(\d+)/g;
    while ((m = re.exec(this)) !== null) if (low === null || +m[1] < low) low = +m[1];
    return low === null ? String(this) : this.split("%" + low).join(String(v));
};
function qsTr(s) { return s; }
function make(win, net, ask, local) {
    @BYACCT@
    @NOWAY@
    @TRASH@
    return { byAcctFolder: byAcctFolder, noWayBack: noWayBack, trash: trash };
}
// One Delete in a made-up window. `answer` is what the person says to the question (null: the question is still open);
// `oldFault` judges every message by the first one, the way it was before the fix.
function run(spec, answer, oldFault) {
    var out = { calls: [], asked: [], said: [], dropped: 0, offers: [], adds: [] };
    var win = {
        folder: "INBOX", curMsg: null, curKey: "", targets: spec.targets, folders: spec.folders,
        useFolder: function (aid, use) { return use === "trash" ? (spec.bins[aid] || "") : ""; },
        acctById: function (id) { return { id: id }; },
        acctName: function (a) { return a ? "Account " + a.id : ""; },
        drop: function (t) { out.dropped += t.length; },
        offerUndo: function (words, n, what) { var u = { words: words, n: n, what: what }; out.offers.push(u); return u; },
        undoAdd: function (u, aid, r) { out.adds.push(aid); },
        say: function (s) { out.said.push(s); },
        sync: function () {}, loadFolders: function () {}
    };
    var net = { run: function (args, cb) { out.calls.push(args); cb({ ok: true }); } };
    var ask = { show: function (o, cb) { out.asked.push({ title: o.title, body: o.body, detail: o.detail, choices: o.choices, defaultId: o.defaultId }); if (answer) cb(answer); } };
    var f = make(win, net, ask, { run: function () {} });
    win.byAcctFolder = f.byAcctFolder;
    win.noWayBack = oldFault ? function () { return f.noWayBack(spec.targets[0].acct, spec.targets[0].folder); } : f.noWayBack;
    f.trash();
    return out;
}
var lists = { a: [{ name: "INBOX" }, { name: "Trash" }], b: [{ name: "INBOX" }, { name: "Trash" }], c: [{ name: "INBOX" }] };
var mixed = { targets: [{ acct: "a", folder: "INBOX", uid: 11 }, { acct: "a", folder: "INBOX", uid: 12 }, { acct: "b", folder: "Trash", uid: 21 }], bins: { a: "Trash", b: "Trash" }, folders: lists };
var safe = { targets: [{ acct: "a", folder: "INBOX", uid: 11 }, { acct: "b", folder: "INBOX", uid: 21 }], bins: { a: "Trash", b: "Trash" }, folders: lists };
var binless = { targets: [{ acct: "a", folder: "INBOX", uid: 11 }, { acct: "c", folder: "INBOX", uid: 31 }], bins: { a: "Trash" }, folders: lists };
var unread = { targets: [{ acct: "d", folder: "INBOX", uid: 41 }], bins: {}, folders: {} };
console.log(JSON.stringify({
    open: run(mixed, null, false), no: run(mixed, "cancel", false), yes: run(mixed, "del", false), old: run(mixed, null, true),
    safe: run(safe, null, false), binlessOpen: run(binless, null, false), binlessYes: run(binless, "del", false), unread: run(unread, null, false)
}));
"""


def asks_first(r):
    """A mixed selection: the question is on the screen and nothing has left for the server."""
    return len(r["asked"]) == 1 and r["calls"] == [] and r["dropped"] == 0


def part_delete(mail):
    print("== 3. Mail: Delete is decided for each account's folder on its own")
    src = {n: mail.fn(n) for n in ("byAcctFolder", "noWayBack", "trash")}
    ok(all(src.values()), "Mail.qml still has byAcctFolder, noWayBack and trash", [n for n, v in src.items() if not v])
    if not all(src.values()):
        return
    t = src["trash"]
    ok(has(t, r"win\.byAcctFolder\(t\)") and has(t, r"keys\.filter\(function \(k\) \{[^}]*win\.noWayBack\(p\[0\], p\[1\]\)"), "trash() asks noWayBack for every account's folder, not once")
    ok(has(t, r'forever \? args\.concat\(\["--forever"\]\) : args') and len(re.findall(r"--forever", t)) == 1, "only a group that is going for good is sent with --forever")
    ok(has(t, r"if \(!nGone\) \{ go\(\); return; \}") and has(t, r'function \(id\) \{ if \(id === "del"\) go\(\); \}'), "nothing goes for good before the person says so")
    ok(has(t, r'detail: qsTr\("Deleted for good: %1"\)\.arg\(whose\(gone\)\)') and has(t, r'qsTr\("Moved to Trash: %1"\)\.arg\(whose\(kept\)\)'), "the question names whose mail goes for good and whose only moves")
    ok(has(src["noWayBack"], r'win\.useFolder\(aid, "trash"\)') and has(src["noWayBack"], r"bin \? folder === bin : \(win\.folders\[aid\] \|\| \[\]\)\.length > 0"),
       "noWayBack: in the Trash already, or an account that is known to have no Trash")
    if not shutil.which("node"):
        print("note  node is not installed here: the functions are only read, not run")
        return
    js = HARNESS.replace("@BYACCT@", src["byAcctFolder"]).replace("@NOWAY@", src["noWayBack"]).replace("@TRASH@", src["trash"])
    r = subprocess.run(["node", "-"], input=js, capture_output=True, text=True, timeout=60)
    ok(r.returncode == 0 and r.stdout.strip().startswith("{"), "the three functions run as they stand in Mail.qml", (r.stderr or r.stdout)[-600:])
    if r.returncode != 0:
        return
    w = json.loads(r.stdout)
    ok(asks_first(w["open"]), "two accounts chosen, one message in its Trash already: it asks first and nothing leaves", w["open"])
    ok(not asks_first(w["old"]), "self-check: the old fault (one answer from the first message for all) is caught", w["old"])
    q = w["open"]["asked"][0] if w["open"]["asked"] else {}
    ok(q.get("title") == "Delete this message for good?" and q.get("defaultId") == "del" and [c.get("id") for c in q.get("choices") or []] == ["del"], "the question counts only what goes for good", q)
    ok(q.get("detail") == "Deleted for good: Account b (1)\nMoved to Trash: Account a (2)", "the question says which account loses mail for good and which keeps it in Trash", q.get("detail"))
    ok(w["no"]["calls"] == [] and w["no"]["dropped"] == 0 and w["no"]["offers"] == [], "any answer but Delete leaves every message where it is", w["no"])
    yes = w["yes"]
    ok(sorted(yes["calls"]) == [["trash", "a", "INBOX", "11,12"], ["trash", "b", "Trash", "21", "--forever"]], "after Delete: the first account's mail moves to Trash, only the second's goes for good", yes["calls"])
    ok(len(yes["offers"]) == 1 and yes["offers"][0]["what"] == "trash" and yes["adds"] == ["a"], "Undo is offered for what moved to Trash, never for what is gone", (yes["offers"], yes["adds"]))
    ok(yes["said"] == ["2 moved to Trash, 1 deleted for good"] and yes["dropped"] == 3, "and it says what happened to each", yes["said"])
    safe = w["safe"]
    ok(safe["asked"] == [] and sorted(safe["calls"]) == [["trash", "a", "INBOX", "11"], ["trash", "b", "INBOX", "21"]] and sorted(safe["adds"]) == ["a", "b"], "two accounts, both with a Trash: no question, nothing goes for good", safe)
    ok(asks_first(w["binlessOpen"]) and "no Trash folder" in (w["binlessOpen"]["asked"][0]["body"] if w["binlessOpen"]["asked"] else ""), "an account that has no Trash folder: it asks first and says why", w["binlessOpen"])
    ok(sorted(w["binlessYes"]["calls"]) == [["trash", "a", "INBOX", "11"], ["trash", "c", "INBOX", "31", "--forever"]], "and after Delete only that account's message goes for good", w["binlessYes"]["calls"])
    ok(w["unread"]["calls"] == [["trash", "d", "INBOX", "41"]], "an account whose folders are not read yet is never sent --forever unasked", w["unread"])


# ══ 4. the centerpiece is there and wired ════════════════════════════════════════════════════════════════════════
def calls(text, doc):
    """What a part asks of its window that the window does not have: `win.name` with no such property, function or signal."""
    own = doc.declared() | {"visible", "width", "height", "active", "close", "takeKeys", "activeFocus"}
    return sorted({n for n in re.findall(r"\bwin\.(\w+)", blank(text)) if n not in own and not n.endswith("Changed")})


def part_mail(d):
    print("== 4a. Mail: the Inbox and the reading stage")
    src = d.src
    pool, crest, emblem = d.part("PlumPool"), d.part("Crest"), d.part("Emblem")
    ok(has(pool, r"Theme\.calTodayPool") and not has(pool, r"Theme\.mbK|#[0-9A-Fa-f]{6}"), "the pool every emblem stands on is the look's own velvet plum, with no colour written by hand")
    ok(has(crest, r"PlumPool\s*\{") and has(crest, r"textFormat:\s*Text\.PlainText") and has(crest, r"property bool vip") and has(crest, r"Theme\.swaAccInk"), "the sender's crest: initials as plain text on the pool, a ring only for a VIP")
    ok(has(emblem, r"PlumPool\s*\{") and has(emblem, r"NyxIcon\s*\{"), "the emblem: one glyph on the pool")
    ok(has(src, r"Crest\s*\{\s*name:\s*win\.body && win\.body\.from \? win\.body\.from\.name[^}]*vip:[^\n]*win\.vipSet\["), "the message stage wears the sender's crest, ringed from the VIP list")
    rule = d.block("subjRule")
    ok(has(rule, r"property real run: 1") and has(rule, r"Theme\.calTodayPool") and has(rule, r"function onBodyChanged\(\) \{ if \(win\.body && !Theme\.stillMotion\) subjRun\.restart\(\); \}"),
       "a plum hairline under the open subject, drawn in once per message and still under Reduce motion")
    chip = d.block("chip")
    ok(has(chip, r"readonly property string kind: win\.fileKind\(chip\.modelData\.name\)") and has(chip, r"chip\.kind \+ ") and has(chip, r"win\.fmtSize\("), "an attachment chip says its kind beside its size")
    ok(has(chip, r"activeFocusOnTab: true") and has(chip, r"Keys\.onReturnPressed: win\.openAttachment\(chip\.modelData, false\)") and has(chip, r"Keys\.onEnterPressed: win\.openAttachment\(chip\.modelData, false\)")
       and has(chip, r"FocusRing\s*\{[^}]*active: chip\.activeFocus") and has(chip, r"Accessible\.onPressAction: win\.openAttachment\(chip\.modelData, false\)"), "Tab reaches a chip, Enter opens it and the ring shows where the keys are")
    ok(has(chip, r"PlumPool\s*\{[^}]*visible: !chip\.modelData\.risky") and has(chip, r"Theme\.swaWarnMi"), "a risky attachment keeps its warning: it gets no plum to stand on")
    row = d.block("row")
    ok(has(row, r"property bool lit: false") and has(row, r"ListView\.onPooled: row\.lit = false") and has(row, r"HoverHandler\s*\{ id: rowHov; onHoveredChanged: if \(hovered\) row\.lit = true \}")
       and has(row, r"Loader\s*\{[^{]*active: row\.lit \|\| row\.current"), "a row's light is made the first time the hand or the choice is on it, and a reused row starts dark")
    light = d.block("rowLight")
    ok(has(light, r"rowHov\.point\.position\.x") and has(light, r"Theme\.calTodayPool") and has(light, r"Behavior on opacity \{ NumberAnimation \{ duration: Theme\.durHover"), "the light follows the pointer along the row")
    ok(has(light, r"FocusRing\s*\{[^}]*active: row\.current && win\.keyNav && keyHost\.activeFocus"), "the row the keys are on wears the focus ring")
    ok(len(re.findall(r"win\.keyNav = true", d.code)) == 1 and has(src, r"Keys\.onPressed: function \(ev\) \{ ev\.accepted = win\.onKey\(ev\.key, ev\.modifiers, ev\.text\); if \(ev\.accepted\) win\.keyNav = true; \}")
       and has(row, r"onTapped: function \(ep\) \{ win\.keyNav = false; win\.selectAt\("), "the ring comes with a key that was understood and goes when the hand takes over")
    ok(has(row, r"active: row\.unread && row\.fresh && !Theme\.stillMotion && win\.beaten\[row\.k\] !== true") and has(src, r"readonly property real freshFloor: \(win\.syncedAt > 0 \? win\.syncedAt : Date\.now\(\)\) / 1000 - 3600"),
       "the unread dot beats only for mail that has just come in, and never under Reduce motion")
    beat = d.block("beat")
    ok(has(beat, r"Component\.onCompleted: win\.beaten\[row\.k\] = true") and has(beat, r"loops: 3") and has(beat, r"running: true") and has(beat, r"Theme\.durCeremony"), "a message's dot beats three times, once: scrolling it back in does not start it again")
    lst = d.outer("listEmblem")
    ok(has(d.block("listEmblem"), r'listEmblem\.zero \? "check"') and has(d.block("listEmblem"), r'win\.folderUse === "inbox"'), "an Inbox with nothing waiting wears the check")
    ok(has(lst, r'Tool\s*\{[^}]*mark: qsTr\("Check for new mail"\)[^}]*onTapped: win\.checkAll\(\)') and has(lst, r'qsTr\("Getting your mail…"\)') and has(lst, r'qsTr\("No unread mail\. Nice\."\)'),
       "the empty list keeps every word it had and offers to check for mail")
    wel = d.block("welcome")
    ok(has(wel, r"Emblem\s*\{") and has(wel, r'win\.serverResults \? qsTr\("Search results"\) : win\.folderLabel') and has(wel, r"win\.unreadHere") and has(wel, r"win\.weekNote"), "nothing chosen: the folder's name, what is unread and the week's arrivals")
    ok(has(wel, r"onTapped: win\.compose\(null\)") and has(wel, r"onTapped: win\.checkAll\(\)") and has(wel, r'onTapped: win\.openSheet\("keys"\)'), "the welcome card writes, checks for mail and shows the keys")
    ok(has(wel, r'qsTr\("Pick a message to read it here\."\)') and has(wel, r'mark: qsTr\("Try again"\); onTapped: win\.loadBody\(win\.curMsg\)') and has(wel, r'qsTr\("%1 messages selected"\)'), "and still says what it said: pick one, several chosen, try again")
    mine = "\n".join(centerpiece(d).values())
    ok(not calls(mine, d), "everything the centerpiece asks of the window is there", calls(mine, d))
    if shutil.which("node"):
        js = d.fn("fileKind") + '\nconsole.log(JSON.stringify([fileKind("Report.pdf"), fileKind("a.tar.gz"), fileKind("README"), fileKind(null), fileKind("x.toolongext"), fileKind("photo.JPEG")]));'
        r = subprocess.run(["node", "-"], input=js, capture_output=True, text=True, timeout=30)
        ok(r.returncode == 0 and json.loads(r.stdout or "[]") == ["PDF", "GZ", "", "", "", "JPEG"], "a file's kind is its ending in capitals, and nothing when it has none", (r.stdout + r.stderr)[-300:])


def part_notes(d):
    print("== 4b. Notes: the writing canvas")
    src = d.src
    bar = d.block("focusBar")
    ok(has(bar, r"editor\.activeFocus") and has(bar, r"editor\.selectedText") and has(bar, r"focusBar\.picked\.length > 0 \? focusBar\.pickedWords : win\.wordCount") and has(bar, r"focusBar\.picked\.length > 0 \? focusBar\.picked\.length : win\.charCount"),
       "the focus bar counts the note, or the words picked out while some are")
    ok(has(bar, r"Figure\s*\{ value: NM\.grouped\(focusBar\.words\)") and has(bar, r"Figure\s*\{ value: NM\.readText\(focusBar\.words\)") and has(bar, r'Accessible\.name: qsTr\("%1 words, %2 characters, %3 to read"\)'), "its pill: words, characters and time to read, live")
    star = d.block("pinStar")
    ok(has(star, r"activeFocusOnTab: true") and has(star, r'TapHandler\s*\{ onTapped: win\.togglePin\(""\) \}') and all(has(star, r'Keys\.on%sPressed: win\.togglePin\(""\)' % k) for k in ("Return", "Enter", "Space"))
       and has(star, r"FocusRing\s*\{"), "the pin star pins by hand and by key, and shows the keys' ring")
    ok(has(star, r'kbd: "Ctrl\+Shift\+P"') and has(src, r'sequences: \["Ctrl\+Shift\+P"\][^}]*onActivated: win\.togglePin\(""\)'), "its tip names the shortcut that really pins")
    ok(has(star, r"id: pinGlow") and has(star, r"Theme\.calTodayPool") and has(star, r"function onPinnedChanged\(\) \{ if \(focusBar\.pinned && !Theme\.stillMotion\) pinSwell\.restart\(\); \}"), "a pinned note's star glows on plum, and swells once when it is pinned")
    ok(has(bar, r'MbDot\s*\{ tone: focusBar\.level === 2 \? "bad" : focusBar\.level === 1 \? "hot" : "live"') and has(bar, r'qsTr\("NOT SAVED"\)') and has(bar, r'qsTr\("Unsaved"\)') and has(bar, r'qsTr\("Saved %1"\)'),
       "the saved mark tells saved, unsaved and not saved apart by its dot and its word")
    ok(has(bar, r"function onSavedAtChanged\(\) \{ if \(win\.savedAt\.length > 0 && !Theme\.stillMotion\) saveBeat\.restart\(\); \}") and "savedAt" in d.declared(), "and beats once each time the note is written to disk")
    row = d.block("row")
    ok(has(row, r"property bool lit: false") and has(row, r"Loader\s*\{[^{]*active: row\.lit \|\| \(row\.current && lv\.activeFocus\)") and has(row, r"onHoveredChanged: if \(hovered\) row\.lit = true"), "a note card's light is made the first time the hand or the keys are on it")
    light = d.block("cardLight")
    ok(has(light, r"rowHov\.point\.position\.x") and has(light, r"Theme\.calTodayPool") and has(light, r"FocusRing\s*\{[^}]*active: row\.current && lv\.activeFocus"), "the light follows the pointer, and the card the keys are on wears the ring")
    ok(has(row, r"NM\.ago\(|row\.modelData\.(?:snippet|preview)|win\.snippetOf\(|\.modified"), "a card still carries its date and its first lines")
    blank_ = d.block("blankStage")
    kinds = re.findall(r'kind: "(\w+)"', blank_)
    ok(kinds == ["blank", "checklist", "meeting", "today"] and has(blank_, r'function begin\(kind\) \{ if \(kind === "today"\) win\.openToday\(\); else win\.createNote\(kind\); \}'), "a fresh notebook offers four ways to begin", kinds)
    make = d.fn("createNote")
    ok(all(has(make, r'kind === "%s"' % k) for k in ("checklist", "meeting")) and bool(d.fn("openToday")), "and each of them is one the notebook knows how to make")
    ok(has(blank_, r"activeFocusOnTab: true") and all(has(blank_, r"Keys\.on%sPressed: blankStage\.begin\(start\.modelData\.kind\)" % k) for k in ("Return", "Enter", "Space"))
       and has(blank_, r"TapHandler\s*\{ id: startTap; onTapped: blankStage\.begin\(start\.modelData\.kind\) \}") and has(blank_, r"FocusRing\s*\{"), "a start tile answers the hand, Tab, Enter and Space")
    ok(has(blank_, r'blankStage\.fresh \? qsTr\("Nothing here yet\."\) : qsTr\("No note open"\)') and has(blank_, r"visible: blankStage\.roomFor") and has(blank_, r"visible: !blankStage\.roomFor"), "it tells an empty notebook from a closed note, and a narrow window keeps the one New note button")
    mine = "\n".join(centerpiece(d).values())
    ok(not calls(mine, d), "everything the centerpiece asks of the window is there", calls(mine, d))


def part_calendar(d, ag):
    print("== 4c. Calendar: today and the month")
    src = d.src
    hero = d.block("heroDate")
    ok(has(hero, r"id: heroNum") and has(hero, r"text: String\(win\.selDay\)") and has(hero, r"font\.pixelSize: heroDate\.big \? Theme\.tDisplay \* 2 \+ Theme\.s6 : Theme\.tDisplay \+ Theme\.s4") and has(hero, r'Qt\.formatDate\(heroDate\.day, "dddd"\)') and has(hero, r'Qt\.formatDate\(heroDate\.day, "MMMM yyyy"\)'),
       "the hero date: the day's number large, its weekday and month beside it")
    clock = d.block("heroClock")
    ok(has(clock, r"visible: heroDate\.today") and has(clock, r"text: CL\.timeLabel\(win\.now\.getHours\(\) \* 60 \+ win\.now\.getMinutes\(\), win\.use12h\)") and has(clock, r'heroDate\.byDay \? "sun" : "moon"')
       and has(d.block("heroToday"), r"visible: heroDate\.today") and has(d.block("heroToday"), r'qsTr\("Today"\)'), "today it says so and carries the live time in the chosen clock, with the sun by day and the moon by night")
    ok(has(clock, r"x: heroDate\.big \? 0 : parent\.width - width") and has(d.block("heroDay"), r"width: parent\.width - \(heroClock\.visible && !heroDate\.big \? heroClock\.width \+ Theme\.s3 : 0\)") and has(d.block("heroDay"), r"elide: Text\.ElideRight")
       and has(d.block("heroMonth"), r"width: Math\.min\(implicitWidth, heroMonth\.width - \(heroToday\.visible \? heroToday\.width \+ heroMonth\.spacing : 0\)\)") and len(re.findall(r"elide: Text\.ElideRight", hero)) == 2,
       "every line of the hero is held to the day panel's width: a long weekday, month or time is shortened, never cut off by the edge")
    ok(has(src, r"property var now: new Date\(\)") and has(src, r"win\.now = n;"), "the time it shows is the window's own clock, which keeps running")
    ok(has(hero, r"Accessible\.name: Qt\.locale\(\)\.toString\(heroDate\.day") and has(hero, r"Theme\.calTodayPool"), "it is read out as one date, and stands on a plum hairline")
    nxt = d.block("hero")
    ok(has(nxt, r'qsTr\("Now · %1 left"\)') and has(nxt, r'qsTr\("Next in %1"\)') and has(nxt, r"win\.nextEvent"), "the next-up line under it still counts down to what is next")
    ring = d.block("todayRing")
    ok(has(ring, r"visible: cell\.isToday") and has(ring, r'color: "transparent"') and has(ring, r"border\.color: Theme\.swaAccInk") and has(ring, r"x: dnum\.x - "), "today's number wears a lit ring in any month, and stays a number")
    day = d.holding(r"readonly property bool keyed\b")
    ok(has(day, r"readonly property bool keyed: cell\.isSel && win\.keyNav && keyHost\.activeFocus") and has(day, r"opacity: keyed \|\| cellHov\.hovered \? 1 : 0") and has(day, r"border\.width: keyed \? Theme\.focusW : Theme\.hair")
       and has(day, r"border\.color: keyed \? Theme\.swaFocusRing : ") and has(day, r"Behavior on opacity \{ NumberAnimation \{ duration: Theme\.durHover"), "every day answers the hand with a quiet ring, and the day the keys are on wears the focus ring")
    cell = d.block("cell")
    ok(len(re.findall(r"win\.keyNav = true", d.code)) == 1 and has(src, r"Keys\.onPressed: function \(ev\) \{ ev\.accepted = win\.onKey\(ev\.key, ev\.modifiers\); if \(ev\.accepted\) win\.keyNav = true; \}")
       and has(cell, r"onTapped: \{ win\.keyNav = false; win\.pickDay\(cell\.cy, cell\.cm, cell\.cd\); win\.takeKeys\(\); \}"), "the ring comes with a key that was understood and goes when the hand picks a day")
    dot = d.block("catDot")
    ok(has(dot, r"required property int index") and has(dot, r"color: Theme\.soften\(Theme\.calTodayPool, 0\.95\)") and has(dot, r"color: win\.colourOf\(cell\.dayEv\[catDot\.index\]\)"), "an event dot is its calendar's colour on a bed of velvet plum")
    mine = "\n".join(centerpiece(d).values())
    ok(not calls(mine, d), "everything the centerpiece asks of the window is there", calls(mine, d))
    row, light = ag.block("row"), ag.block("cardLight")
    ok(has(row, r"property bool lit: false") and has(row, r"Loader\s*\{[^{]*active: row\.lit\b") and has(row, r"HoverHandler\s*\{ id: rh;[^}]*onHoveredChanged: if \(hovered\) row\.lit = true \}"), "an agenda card's light is made the first time the hand is on it")
    ok(has(light, r"Theme\.calTodayPool") and has(light, r"position: cardLight\.at"), "and follows the pointer along the card")
    ok(len(re.findall(r"Theme\.calTodayPool", ag.code)) >= 8 and has(row, r"Theme\.soften\(Theme\.calTodayPool, grp\.today \? 0\.95 : 0\.6\)"), "the agenda's spine, dots, today's line and empty state stand on the same plum")
    ok(not has(ag.code, r"\b(?:StartSlab|SetSlab|SeptSlab|WidgetGlass|MbGlass|GlassMaterial)\s*\{"), "the agenda draws no glass of its own: it is printed on the window's one sheet")


# ══ 5. nothing new to translate ══════════════════════════════════════════════════════════════════════════════════
def unquote(s):
    try:
        return json.loads('"' + s + '"')
    except ValueError:
        return s


def catalogue(text):
    """{(context, words)} of a .pot file."""
    pairs, buf, key = set(), {}, None
    for line in text.split("\n") + [""]:
        m = re.match(r'(msgctxt|msgid|msgid_plural|msgstr(?:\[\d+\])?)\s+"(.*)"\s*$', line)
        if m:
            key = m[1]
            buf[key] = unquote(m[2])
        elif line.startswith('"') and key:
            buf[key] += unquote(line.strip()[1:-1])
        elif not line.strip():
            if buf.get("msgid"):
                pairs.add((buf.get("msgctxt", "").split("|")[0], buf["msgid"]))      # Qt writes a context as `Name|`
            buf, key = {}, None
    return pairs


def words_of(text):
    return sorted({unquote(m) for m in re.findall(r'\bqsTr\(\s*"((?:[^"\\]|\\.)*)"', text)})


def part_words(docs):
    print("== 5. the centerpiece adds nothing to translate")
    probe = 'msgctxt "Mail|"\nmsgid "Try again"\nmsgstr ""\n\nmsgctxt "Notes|"\nmsgid ""\n"Nothing here "\n"yet."\nmsgstr ""\n'
    ok(catalogue(probe) == {("Mail", "Try again"), ("Notes", "Nothing here yet.")}, "self-check: a catalogue is read, long lines too", catalogue(probe))
    ok(words_of('text: a ? qsTr("One \\"two\\"") : qsTr("%1 left").arg(n)') == ["%1 left", 'One "two"'], "self-check: the words of a part are read out of it")
    path = os.path.join(ROOT, "i18n", "nyxus-shell.pot")
    if not os.path.exists(path):
        print("note  no catalogue in this tree (i18n/nyxus-shell.pot): the words are not checked")
        return
    with open(path, encoding="utf-8") as fh:
        pot = catalogue(fh.read())
    ok(("Mail", "__no_such_words__") not in pot and len(pot) > 1000, "self-check: words the catalogue lacks would be missed")
    for doc in docs:
        ctx = doc.name[:-4]
        used = words_of("\n".join(centerpiece(doc).values()))
        lost = [w for w in used if (ctx, w) not in pot]
        ok(not lost, "%s: all %d of the centerpiece's own words are in the catalogue already" % (doc.name, len(used)), lost)


DOCS = [Doc(f) for f in QML]
BY = {d.name: d for d in DOCS}
part_whole(DOCS)
part_gates()
part_delete(BY["Mail.qml"])
part_mail(BY["Mail.qml"])
part_notes(BY["Notes.qml"])
part_calendar(BY["CalendarApp.qml"], BY["CalAgenda.qml"])
part_words(DOCS)
print("test_fable_centerpiece_pim: " + ("%d FAILED" % fails if fails else "PASS"))
sys.exit(1 if fails else 0)
