#!/usr/bin/env python3
"""T-0246 / T-0247: the editor never writes loss over the user's data — the real window, driven.

Cases A–E are the T-0246 holes; F–M prove the T-0247 rules R1–R8 and the checker's findings 1–7,
each on the files the OS keeps, not on source text:

A) A clean restored tab whose file cannot be read came back as an EMPTY pane, and a save then wrote
   that emptiness (or a stray keystroke) over the real file on disk. The file must stay untouched (R3).
B) When the saved session could not be read, the next session save wrote an empty tab list over the
   good session.json. A session the editor never managed to read must not be replaced by nothing (R6).
C) An Untitled tab whose buffer can't be read must not let a keystroke overwrite the only copy (R1, R5).
D) A tab with a path AND unsaved changes, buffer unreadable but the file fine, must keep the buffer (R1).
E) A session read that merely DIED does not cost the old tabs (R6).
F) A damaged session.json (and editor.json) with a good .bak brings the tabs and the recent list back,
   with the note — never an empty window over a readable backup (finding 1, R6).
G) A good save of a tab whose kept copy could not be read frees only its OWN copy: what was typed got
   crash copies of its own, and the unreadable old copy stays in buffers/ (finding 2, R1, R5).
H) An unread tab with one letter typed comes back after a restart WITH its banner and still refuses a
   plain save: the good file is not written over (finding 4, R2, R3).
I) A file that becomes readable again is never loaded over typed text — not by checkDisk, not by
   Try again (findings 3 and 6, R4).
J) Kept text that reads again on retry comes back in a tab of its own beside the typed text (R4), and
   an empty clean Untitled row asks for no restore and fires no false notice (finding 7).
K) R7: a late (retried) session whose dirty row names a file that is open already — its kept text comes
   back in a tab of its own, never as an orphan (finding 5).
L) Kept text that no session row names any more is offered back once; declining leaves the buffer in
   buffers/ and records it, so it is not offered again (the orphan flow).
M) Healthy use: open, edit, save, close, restart — no banner and no notice beyond the save's own (R8).

N–W are the holes a second reading found (the audit in e013e38d):
N) While a tab's text is still on its way nothing can be typed over it or saved over the file; the row stays as it was;
   the same when the text is no longer kept and the file can not be read either (R1, R3). A tab that never saw its file
   says so after a restart also when its banner had been put away (R2).
O) What is typed while the file is read again is never replaced: not by following the disk, not by "Try again", and
   "Load theirs" covers only what was there when it was pressed (R4).
P) A text that reaches the helper cut off is written nowhere: not over the file, not over the last good copy (R1).
Q) Close, "Save", and typing on while it is saved: the tab stays and asks again (R1).
R) "Keep mine" and "Save again" hold for the version of the file they were said about, not for a later one (R3).
S) A session row older than its buffer (the shell ended in between): the text comes back beside the file; a copy that is
   the same as the file is put away without a word; undone typing leaves no copy behind (R1, R6, R8).
T) A damaged session without a backup: the kept texts are offered; one that can not be read is said. A session that can
   not be read just now is not written over. A closed buffers folder is not "no longer kept" (R6).
U) A helper that hangs holds no crash copy back, the window is not let go meanwhile, and a helper that does not listen
   to "stop" is ended, so saving works again (R5).
V) A tab closed without saving and brought back has a crash copy of its own again at once (R5).
W) Healthy restart with an unsaved tab: both texts are back, no banner, no notice (R8).
X) The crash copy of one tab fails, that of another lands: each tab says what is true for itself, and the failed copy is
   tried again until it lands.
Y) A copy failed, then the text was saved and the tab closed: the window does not go on saying that text was lost.

    python3 test_t0246_editor_keeps_text.py [TREE [AM N O ...]]     TREE: the quickshell folder to test
The runner takes it in three parts, side by side: all of it takes longer than one test may.
"""
import fcntl, json, os, pathlib, shutil, subprocess, sys, tempfile

def real(tool):
    # the runner puts TRIPWIRE stand-ins first on PATH; the sealed boot below
    # needs the real cage and qs, and nothing else steps past a stand-in
    for d in os.environ.get("PATH", "/usr/bin").split(os.pathsep):
        p = os.path.join(d or ".", tool)
        try:
            if os.path.isfile(p) and os.access(p, os.X_OK) and b"TRIPWIRE" not in open(p, "rb").read(256):
                return p
        except OSError:
            pass
    return None


QS = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else pathlib.Path(__file__).resolve().parents[1]).resolve()
BASE = pathlib.Path(os.environ.get("NYX_TEST_TMP", pathlib.Path.home() / ".nyx-test" / "tmp"))
BASE.mkdir(parents=True, exist_ok=True)
RUN = pathlib.Path(tempfile.mkdtemp(prefix="ed-", dir=BASE))
PROBE = "qs-probe-t0246.qml"
REAL_WORDS = "the real words, kept safe\n"

# loads the real Editor window, then walks STEPS: [ms-to-wait-after, function () { ... }].
# Every non-empty notice is recorded; a STATE line is printed by dump(tag), and once more at the end.
PROBE_QML = """import Quickshell
import Quickshell.Io
import QtQuick
ShellRoot {
    Scope {
        id: w
        property int at: -1
        property int waits: 0
        property var notices: []
        property string words: ""
        property var steps: [STEPS]
        Loader { id: ld }
        Connections {
            target: ld.item
            ignoreUnknownSignals: true
            function onNoticeChanged() { if (ld.item.notice.length) w.notices = w.notices.concat([ld.item.notice]); }
        }
        Process { id: sh; onExited: w.nextSh() }
        property var shq: []
        function run(c) { w.shq = w.shq.concat([c]); if (!sh.running) w.nextSh(); }
        function nextSh() { if (!w.shq.length) return; sh.command = ["sh", "-c", w.shq[0]]; w.shq = w.shq.slice(1); sh.running = true; }
        // presses the button with these words in the tab in front, as a click does
        function tap(words) {
            var todo = [ld.item.cur];
            while (todo.length) {
                var it = todo.shift();
                if (!it || !it.visible) continue;
                if (it.mark === words && typeof it.tapped === "function") { it.tapped(); return; }
                for (var i = 0; i < it.children.length; i++) todo.push(it.children[i]);
            }
            console.log("NOBUTTON " + words);
        }
        function dump(tag) {
            var e = ld.item, rows = JSON.parse(e.sessionBlob()).tabs, o = [], was = e.tabIndex;
            for (var i = 0; i < rows.length; i++) {
                e.tabIndex = i;
                var c = e.cur;
                o.push({ id: rows[i].id, keptOld: String(rows[i].keptOld || ""), path: String(rows[i].path || "").split("/").pop(),
                         title: rows[i].title, text: c ? c.text().substring(0, 60) : "", chars: c ? c.textLength() : -1,
                         dirty: c ? c.dirty : false, banner: c ? c.shownBanner : "", status: e.statusWords });
            }
            e.tabIndex = was;
            var c2 = e.cur;
            console.log("STATE\\u001f" + JSON.stringify({ tag: tag, words: w.words, tabs: e.tabIndex, count: rows.length,
                banner: c2 ? c2.shownBanner : "none", chars: c2 ? c2.textLength() : -1,
                notice: e.notice, notices: w.notices, recent: e.recent.length, all: o,
                sheet: JSON.parse(e.ipcDoor.state()).sheet, held: e.slotUnsaved(), front: was, rows: rows }));
        }
        Timer {
            id: t; interval: 900; running: true
            onTriggered: w.go()
        }
        function go() {
            if (w.at < 0) {
                if (ld.status === Loader.Null) ld.setSource(Qt.resolvedUrl("Editor.qml"));
                if (ld.status === Loader.Error) { console.log("LOADFAIL"); Qt.quit(); return; }
                if (ld.status !== Loader.Ready) { if (++w.waits > 15) { console.log("NEVERREADY"); Qt.quit(); return; } t.restart(); return; }
                w.at = 0;
            }
            if (w.at >= w.steps.length) { w.dump("end"); Qt.quit(); return; }
            var s = w.steps[w.at++];
            try { s[1](); } catch (x) { console.log("STEPERR " + w.at + " " + x); }
            t.interval = s[0]; t.restart();
        }
    }
}
"""

# a helper wrapper: verbs named in wrap-dead always die (the file stays readable and
# writable, so only the HELPER fails); "session" dies once when wrap-once exists, so a
# dead helper is told apart from a damaged file. Every verb lands in wrap-log.
# wrap-slow, one rule a line, "verb|part of an argument|how": a number = answers that many seconds late, "hang" = never
# answers and does not listen to "stop", "die" = ends without an answer, "cut" = only the first 5 letters of the text on stdin come through.
WRAP_IO = """#!/usr/bin/env python3
import os, signal, subprocess, sys, time
D = os.path.dirname(os.path.abspath(__file__))
v = sys.argv[1] if len(sys.argv) > 1 else ""
open(os.path.join(D, "wrap-log"), "a").write(v + "\\n")
try: dead = open(os.path.join(D, "wrap-dead")).read().split()
except OSError: dead = []
if v in dead: sys.exit(1)
try: slow = [l.split("|") for l in open(os.path.join(D, "wrap-slow")).read().splitlines() if l]
except OSError: slow = []
for verb, part, how in slow:
    if v != verb or not any(part in a for a in sys.argv[2:]): continue
    if how == "hang":
        signal.signal(signal.SIGTERM, signal.SIG_IGN); time.sleep(600)
    elif how == "die": sys.exit(1)
    elif how == "cut":
        t = sys.stdin.buffer.read()[:5]
        sys.exit(subprocess.run([sys.executable, "-I", "-B", os.path.join(D, "editor-io-real.py")] + sys.argv[1:], input=t).returncode)
    else: time.sleep(float(how))
    break
c = os.path.join(D, "wrap-cnt")
if v == "session" and os.path.exists(os.path.join(D, "wrap-once")) and not os.path.exists(c):
    open(c, "w").write("1"); sys.exit(1)
os.execv(sys.executable, [sys.executable, "-I", "-B", os.path.join(D, "editor-io-real.py")] + sys.argv[1:])
"""


def boot(tag, drive, seed, drive2="", wrap_io=False, dead="", once=False, steps=None, reuse=None, tmo=120, slow=""):
    """One sealed cage boot. Either the legacy (drive, drive2) pair — run at the same beats the old probe
    used — or an explicit `steps` list of (ms, js). `reuse` keeps an earlier boot's home for a restart."""
    tree = RUN / ("tree-" + tag); tree.mkdir()
    subprocess.run("tar --exclude=.git --exclude=.claude --exclude='*.bak*' -cf - . | (cd %s && tar -xf -)" % tree,
                   shell=True, cwd=QS, check=True)
    if wrap_io:
        (tree / "editor-io-real.py").write_text((tree / "editor-io.py").read_text())
        (tree / "editor-io.py").write_text(WRAP_IO)
        if dead: (tree / "wrap-dead").write_text(dead)
        if once: (tree / "wrap-once").write_text("1")
        if slow: (tree / "wrap-slow").write_text(slow + "\n")
    if steps is None:
        steps = [(2700, "ld.item.firstOpen();"), (3600, drive)]
        if drive2: steps.append((2700, drive2))
        steps.append((1800, "void 0;"))
    js = ",\n".join("[%d, function () { %s }]" % (ms, code) for ms, code in steps)
    (tree / PROBE).write_text(PROBE_QML.replace("STEPS", js.replace("@T@", str(tree))))
    if reuse is None:
        h = RUN / ("h-" + tag)
        (h / ".config" / "nyxus").mkdir(parents=True); (h / ".local" / "share").mkdir(parents=True)
        (h / ".cache").mkdir()
        (h / ".config" / "nyxus" / "settings.json").write_text('{"schema_version":5,"look_set":"ice"}')
        ed = h / ".local" / "state" / "nyxus" / "editor"; ed.mkdir(parents=True)
        seed(h, ed)
    else:
        h, ed = reuse
    BOOTS.append(tag)
    r = RUN / ("x%d" % len(BOOTS)); r.mkdir(); r.chmod(0o700)       # short: a display socket's path may have 108 letters at most
    env = {"LANG": "C.UTF-8", "QML_XHR_ALLOW_FILE_READ": "1", "PATH": os.environ["PATH"],
           "HOME": str(h), "XDG_RUNTIME_DIR": str(r), "PYTHONDONTWRITEBYTECODE": "1",
           "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/t0246-bus",
           "WLR_BACKENDS": "headless", "WLR_LIBINPUT_NO_DEVICES": "1", "WLR_RENDERER": "pixman",
           "NYXUS_LOOK": "ice", "QT_QPA_PLATFORM": "wayland"}
    cage = real("cage")
    qs = real("qs") or real("quickshell")
    if not cage or not qs:
        print("  FAIL boot: cage or qs is not installed"); sys.exit(1)
    # app pictures and app window tests queue on the apps lane; the runner
    # passes the machine's real lock files in, a bare run falls back to its own
    lockp = pathlib.Path(os.environ.get("NYX_APPS_LOCK") or os.environ.get("NYX_HEAVY_LOCK")
                or str(pathlib.Path.home() / ".nyx-test" / "apps.lock"))
    lockp.parent.mkdir(parents=True, exist_ok=True)
    with open(lockp, "w") as lk:
        fcntl.flock(lk, fcntl.LOCK_EX)
        p = subprocess.run(["timeout", "-k", "5", str(tmo), cage, "--", qs, "-p", str(tree / PROBE)],
                           env=env, capture_output=True, text=True)
    shutil.rmtree(tree, ignore_errors=True)
    log = p.stdout + p.stderr
    if '"tag":"end"' not in log: log += "\nBOOT %s ended with %s before its last step\n%s" % (tag, p.returncode, log[-1500:])
    runs(tag, log)                               # every boot shows that it got to its last step: a window that never came proves nothing
    return log, h, ed

BAD = []
BOOTS = []
def ok(cond, what, detail=""):
    print(("  ok   " if cond else "  FAIL ") + what + ("" if cond or not detail else "\n       " + str(detail)[:900]))
    if not cond: BAD.append(what)

def states(log):
    out = {}
    for l in log.splitlines():
        if "STATE\u001f" in l:
            try:
                j = json.loads(l.split("STATE\u001f", 1)[1])
                out[j.get("tag", "end")] = j
            except ValueError:
                pass
    return out

def row(i, p=None, dirty=False, title="", m=None, extra=None):
    r = {"id": i, "title": title or (p.name if p else "Untitled"), "path": str(p) if p else "", "dirty": dirty,
         "enc": "utf-8", "eol": "lf", "bom": False, "cursor": 0, "scroll": 0,
         "mtime": (m if m is not None else (p.stat().st_mtime_ns // 1000 if p and p.exists() else 0))}
    r.update(extra or {})
    return r

def runs(tag, log):
    ok("LOADFAIL" not in log and "NEVERREADY" not in log and "STEPERR" not in log and "NOBUTTON" not in log and bool(states(log).get("end")),
       tag + ": the editor window loads and runs", "\n".join(l for l in log.splitlines() if any(w in l for w in ("LOADFAIL", "NEVERREADY", "STEPERR", "NOBUTTON", "BOOT ", "rror")))[-900:] or log[-600:])

def disk(p):
    try: return p.read_text()
    except OSError: return None

def bufs(ed, sub="buffers"):
    return {q.name[:-4]: disk(q) or "" for q in (ed / sub).glob("*.txt")} if (ed / sub).is_dir() else {}

def seeder(tabs, texts=(), session=None):
    def seed(h, ed):
        (ed / "session.json").write_text(session if session is not None else json.dumps({"tabs": tabs, "current": 0, "untitledSeq": 1}))
        b = ed / "buffers"; b.mkdir(mode=0o700)
        for i, t in dict(texts).items(): (b / (i + ".txt")).write_text(t)
    return seed

def doc_(name, text):
    p = RUN / name; p.write_text(text); return p

def at(j, i):
    a = j.get("all", [])
    return a[i] if len(a) > i else {}

FIRST = "Bus.editorOpen = true; ld.item.firstOpen();"


def case_n():
    f1, f2, f3 = doc_("n1.txt", REAL_WORDS), doc_("n2.txt", REAL_WORDS), doc_("n3.txt", REAL_WORDS)
    m2 = f2.stat().st_mtime_ns // 1000; f2.chmod(0)
    kept = "the unsaved words of n1\n"
    typ = 'ld.item.setTab(0); ld.item.cur.insertAtCaret("x"); ld.item.cur.save(false, null); dump("early");'
    log, _, ed = boot("pending", "", seeder([row("tn1", f1, dirty=True), row("tn2", f2, dirty=True, m=m2),
                      row("tn3", f3, dirty=True, extra={"stands": "typed", "fileSeen": False, "banner": ""})], {"tn1": kept, "tn3": "z"}),
        wrap_io=True, slow="restore|tn1|5", steps=[(3000, FIRST), (7000, typ.replace("dump", "w.dump")), (300, "w.dump('late');"),
        (500, 'ld.item.setTab(1); ld.item.cur.insertAtCaret("y");'), (1200, "run('chmod 644 %s');" % f2),
        (1500, "ld.item.setTab(1); ld.item.cur.save(false, null);"), (2500, "ld.item.setTab(2); ld.item.cur.save(false, null);")])
    st = states(log); early, late, end = (st.get(k, {}) for k in ("early", "late", "end"))
    ok(disk(f1) == REAL_WORDS, "N: a save while the text is still on its way does not touch the file", repr(disk(f1)))
    ok(at(early, 0).get("dirty") is True and (early.get("rows") or [{}])[0].get("dirty") is True, "N: meanwhile the row still says that there is unsaved text", json.dumps(early)[:240])
    ok(at(late, 0).get("text") == kept, "N: then the kept text is there, whole", json.dumps(at(late, 0)))
    ok(bufs(ed).get("tn1") == kept, "N: and its copy is still the same", repr(bufs(ed)))
    ok(disk(f2) == REAL_WORDS, "N: text no longer kept and the file not readable: a save writes nothing over it", repr(disk(f2)))
    ok(at(late, 1).get("banner") in ("unread", "unkept"), "N: ... and the tab says that the file could not be read", json.dumps(at(late, 1)))
    ok(at(late, 2).get("banner") == "unread" and at(late, 2).get("text") == "z", "N: a tab that never saw its file says so again after a restart", json.dumps(at(late, 2)))
    ok(disk(f3) == REAL_WORDS, "N: ... and does not save over it", repr(disk(f3)))


def case_o():
    f1, f2 = doc_("o1.txt", "one\n"), doc_("o2.txt", "two\n")
    slow = "run('echo \"open|o1.txt|4\" > @T@/wrap-slow');"
    log, _, _ = boot("typing", "", seeder([row("to1", f1), row("to2", f2)]), wrap_io=True, steps=[(3000, FIRST), (400, slow),
        (2500, "run('echo outside > %s');" % f1),                                    # the tab follows the disk: the file is on its way ...
        (4500, 'ld.item.setTab(0); ld.item.cur.insertAtCaret("typed ");'),              # ... and something is typed
        (1000, "w.dump('followed');"),
        (1500, 'ld.item.setTab(0); if (ld.item.cur.shownBanner === "changed") w.tap("Load theirs"); else ld.item.cur.reload(true);'),
        (5000, 'ld.item.cur.insertAtCaret("later ");'), (500, "w.dump('theirs');"),
        (600, "run('echo \"open|o2.txt|die\" > @T@/wrap-slow');"), (2500, "ld.item.setTab(1); ld.item.cur.reload();"), (400, "w.dump('shut');"),
        (900, 'ld.item.setTab(1); ld.item.cur.insertAtCaret("mine ");'), (900, "run('rm @T@/wrap-slow');"),
        (2500, 'ld.item.setTab(1); if (ld.item.cur.shownBanner === "error") w.tap("Try again"); else ld.item.cur.reload();')])
    st = states(log)
    ok(at(st.get("followed", {}), 0).get("text", "").startswith("typed "), "O: what is typed while the tab follows the disk stays", json.dumps(at(st.get("followed", {}), 0)))
    ok(at(st.get("followed", {}), 0).get("banner") == "changed", "O: ... and the tab says that the file is another one now", json.dumps(at(st.get("followed", {}), 0)))
    ok("later " in at(st.get("theirs", {}), 0).get("text", ""), "O: what is typed after 'Load theirs' was pressed stays", json.dumps(at(st.get("theirs", {}), 0)))
    ok(at(st.get("shut", {}), 1).get("banner") == "error", "O: a file that can not be read again is said", json.dumps(at(st.get("shut", {}), 1)))
    ok(at(st.get("end", {}), 1).get("text", "").startswith("mine "), "O: 'Try again' does not replace what was typed", json.dumps(at(st.get("end", {}), 1)))


def case_p():
    f1 = doc_("p1.txt", REAL_WORDS); long_ = "a longer text, all of it, typed by the person. "
    log, _, ed = boot("cutoff", "", seeder([row("tp1", f1)]), wrap_io=True, steps=[(3000, FIRST),
        (2500, 'ld.item.setTab(0); ld.item.cur.insertAtCaret("%s");' % long_),
        (400, "run('printf \"save||cut\\nbackup||cut\\n\" > @T@/wrap-slow');"),
        (2500, 'ld.item.cur.insertAtCaret("more ");'), (2500, "ld.item.cur.save(false, null);")])
    j = states(log).get("end", {})
    ok(disk(f1) == REAL_WORDS, "P: a cut-off text is not written over the file", repr(disk(f1)))
    ok(long_ + REAL_WORDS in bufs(ed).values(), "P: ... nor over the last good crash copy", repr(bufs(ed)))
    ok(at(j, 0).get("dirty") is True and at(j, 0).get("banner") == "savefail", "P: the tab says that it is not saved", json.dumps(at(j, 0)))


def case_q():
    f1 = doc_("q1.txt", "start\n")
    log, _, _ = boot("closesave", "", seeder([row("tq1", f1)]), wrap_io=True, slow="save||3", steps=[(3000, FIRST),
        (900, 'ld.item.setTab(0); ld.item.cur.insertAtCaret("first ");'), (500, "ld.item.closeTab(0, false);"),
        (900, 'ld.item.ipcDoor.answer("save");'), (4500, 'ld.item.cur.insertAtCaret("second ");'), (400, "w.dump('saved');"),
        (5500, 'if (JSON.parse(ld.item.ipcDoor.state()).sheet) ld.item.ipcDoor.answer("save");')])
    st = states(log); j = st.get("saved", {})
    ok(j.get("count") == 1 and "second " in at(j, 0).get("text", ""), "Q: what was typed while 'Save' ran keeps the tab open", json.dumps(j)[:240])
    ok(j.get("sheet") is True, "Q: ... and it is asked about again", json.dumps(j)[:200])
    ok(st.get("end", {}).get("count") == 0 and "second " in disk(f1), "Q: saved once more, the tab closes and the file has all of it", repr(disk(f1)))


def case_r():
    f1, f2 = doc_("r1.txt", "start\n"), doc_("r2.txt", "start\n")
    log, _, _ = boot("keepmine", "", seeder([row("tr1", f1), row("tr2", f2)]), steps=[(3000, FIRST),
        (900, 'ld.item.setTab(0); ld.item.cur.insertAtCaret("mine ");'), (1800, "run('echo theirs-1 > %s');" % f1),
        (900, 'w.dump("told"); w.tap("Keep mine");'), (1800, "run('echo theirs-2 > %s');" % f1),
        (1800, "ld.item.setTab(0); ld.item.cur.save(false, null);"), (100, "w.dump('asked');"),
        (300, "run('cp %s %s.then');" % (f1, f1)),
        (1800, 'if (JSON.parse(ld.item.ipcDoor.state()).sheet) ld.item.ipcDoor.answer("over");'),
        (1500, "run('rm %s');" % f2), (900, "ld.item.setTab(1); ld.item.cur.checkDisk();"), (100, "w.dump('gone');"),
        (120, "run('echo back-again > %s');" % f2), (1800, 'w.tap("Save again");'), (100, "w.dump('again');")])
    st = states(log)
    ok(at(st.get("told", {}), 0).get("banner") == "changed", "R: the outside change is said", json.dumps(at(st.get("told", {}), 0)))
    ok(disk(RUN / "r1.txt.then") == "theirs-2\n" and st.get("asked", {}).get("sheet") is True, "R: after 'Keep mine' a later outside change is asked about, not written over", repr(disk(RUN / "r1.txt.then")))
    ok(disk(f1) == "mine start\n", "R: 'Save mine anyway' then saves mine", repr(disk(f1)))
    ok(at(st.get("gone", {}), 1).get("banner") == "gone", "R: a deleted file is said", json.dumps(at(st.get("gone", {}), 1)))
    ok(disk(f2) == "back-again\n" and st.get("again", {}).get("sheet") is True, "R: 'Save again' does not write over a file that came back", repr(disk(f2)))


def case_s():
    f1, f2, f3 = doc_("s1.txt", "file one\n"), doc_("s2.txt", "file two\n"), doc_("s3.txt", "file three\n")
    log, h, ed = boot("oldrow", "", seeder([row("ts1", f1), row("ts2", f2), row("ts3", None), row("ts4", f3)],
                      {"ts1": "newer words\nfile one\n", "ts2": "file two\n", "ts3": "only in the copy\n"}), steps=[(4000, FIRST), (100, "w.dump('start');"),
        (1800, "ld.item.setTab(ld.item.indexOfPath('%s')); ld.item.cur.insertAtCaret('gone soon ');" % f3), (100, "run('cp -a $HOME/.local/state/nyxus/editor/buffers $HOME/snap');"),
        (1500, "ld.item.cur.undo();"), (2600, "w.dump('undone'); ld.item.closeTab(ld.item.indexOfPath('%s'), false);" % f3)])
    j = states(log).get("start", {}); t = [x.get("text") for x in j.get("all", [])]
    ok("newer words\nfile one\n" in t and "file one\n" in t, "S: text newer than its session row comes back beside the file", json.dumps(t))
    ok([x for x in j.get("all", []) if x.get("text", "").startswith("newer")][:1] and [x for x in j["all"] if x["text"].startswith("newer")][0]["banner"] == "recovered", "S: ... and says so", json.dumps(j.get("all"))[:260])
    ok(t.count("file two\n") == 1 and len(t) == 5, "S: a copy that is the same as the file makes no tab", json.dumps(t))
    ok("ts2" not in bufs(ed) and bufs(ed, "discarded").get("ts2") == "file two\n", "S: ... it is put away", repr(sorted(bufs(ed))))
    ok("only in the copy\n" in t, "S: an untitled tab is its copy", json.dumps(t))
    snap = {q.name: q.read_text() for q in (h / "snap").glob("*.txt")}
    ok(any(v.startswith("gone soon ") for v in snap.values()), "S: typed text had its copy", repr(snap)[:200])
    ok(not any(v.startswith("gone soon ") for v in bufs(ed).values()), "S: undone typing leaves no copy behind", repr(bufs(ed))[:240])
    log, _, _ = boot("oldrow2", "", None, reuse=(h, ed), steps=[(4000, FIRST), (300, "void 0;")])
    t2 = [x.get("text") for x in states(log).get("end", {}).get("all", [])]
    ok(not any("gone soon" in x for x in t2) and len(t2) == 4, "S: and the next start brings none back", json.dumps(t2))


def case_t():
    log, h, ed = boot("noback", "", lambda h, ed: (seeder([], {"ta1": "words without a row\n", "ta2": "shut words\n", "ta3": ""}, session="{not json")(h, ed),
                      (ed / "buffers" / "ta2.txt").chmod(0)), steps=[(4000, FIRST), (2500, "w.dump('start');")])
    j = states(log).get("start", {}); t = [x.get("text") for x in j.get("all", [])]
    ok(t == ["words without a row\n"], "T: a damaged session without a backup still offers the kept text", json.dumps(t))
    ok(j.get("front") == 0, "T: ... in front, not behind an empty window", repr(j.get("front")))
    n = " ".join(j.get("notices", []))
    ok("damaged" in n and "could not be read" in n, "T: the damage and the text that can not be read are both said", repr(j.get("notices")))
    aside = [q for q in ed.iterdir() if q.name.startswith("session.json.") and q.read_text() == "{not json"]
    ok(bool(aside), "T: the damaged session is set aside, not thrown away", repr(sorted(q.name for q in ed.iterdir())))
    ok((ed / "buffers" / "ta2.txt").exists() and (ed / "buffers" / "ta1.txt").exists(), "T: no copy is let go")
    f1, f2 = doc_("t1.txt", "disk words\n"), doc_("t2.txt", "other\n")
    good = json.dumps({"tabs": [row("tb1", f1, dirty=True)], "current": 0, "untitledSeq": 0})
    log, h, ed = boot("shutsession", "", lambda h, ed: (seeder([], {"tb1": "kept words\n"}, session=good)(h, ed), (ed / "session.json").chmod(0)), steps=[
        (5500, FIRST), (2500, "ld.item.openPath('%s');" % f2), (900, "run('chmod 600 $HOME/.local/state/nyxus/editor/session.json');"),
        (4500, "ld.item.persistAll();")])
    j = states(log).get("end", {}); t = [x.get("text") for x in j.get("all", [])]
    ok("kept words\n" in t, "T: a session that could not be read at first is not written over: its unsaved text is back", json.dumps(t))
    log, h, ed = boot("shutbufs", "", lambda h, ed: (seeder([], {"tb1": "kept words\n"}, session=good)(h, ed), (ed / "buffers").chmod(0)), steps=[
        (4500, FIRST), (500, "void 0;")])
    (ed / "buffers").chmod(0o700)
    j = states(log).get("end", {})
    ok(not any("no longer kept" in x for x in j.get("notices", [])) and at(j, 0).get("banner") == "unkept", "T: a closed folder is not 'no longer kept'", json.dumps(j)[:300])
    ok(bufs(ed).get("tb1") == "kept words\n", "T: ... and the copy is still there", repr(bufs(ed)))


def case_u():
    f1 = doc_("u1.txt", "start\n")
    log, _, ed = boot("hang", "", seeder([row("tu1", f1)]), wrap_io=True, tmo=150, steps=[(3000, FIRST),
        (500, "run('echo \"stat||hang\" > @T@/wrap-slow');"), (900, "ld.item.setTab(0); ld.item.cur.checkDisk();"),
        (300, "w.dump('hung');"), (2500, 'ld.item.cur.insertAtCaret("typed ");'), (500, "run('cp -a $HOME/.local/state/nyxus/editor/buffers $HOME/snap');"),
        (42000, "run('rm @T@/wrap-slow');"), (3000, "ld.item.cur.save(false, null);")])
    st = states(log)
    ok(st.get("hung", {}).get("held") is True, "U: the window is held while the helper still works", repr(st.get("hung", {}).get("held")))
    snap = {q.name: q.read_text() for q in (ed.parents[3] / "snap").glob("*.txt")}
    ok("typed start\n" in snap.values(), "U: typed text is copied although another command hangs", repr(snap))
    ok(disk(f1) == "typed start\n", "U: a helper that does not listen is ended, and saving works again", repr(disk(f1)))


def case_v():
    log, _, ed = boot("reopen", "", seeder([]), steps=[(2500, FIRST), (900, 'ld.item.newTab("");'), (1500, 'ld.item.cur.insertAtCaret("dropped words");'),
        (1500, "ld.item.closeTab(0, true);"), (2500, "ld.item.reopenClosed();")])
    j = states(log).get("end", {})
    ok(at(j, 0).get("text") == "dropped words", "V: Ctrl+Shift+T brings the text back", json.dumps(j)[:200])
    ok("dropped words" in bufs(ed).values(), "V: and it has a crash copy again at once", repr(bufs(ed)))


def case_w():
    f1, f2 = doc_("w1.txt", "clean words\n"), doc_("w2.txt", "disk words\n")
    log, h, ed = boot("well", "", seeder([]), steps=[(2500, FIRST), (1500, "ld.item.openPath('%s');" % f1), (1500, "ld.item.openPath('%s');" % f2),
        (2500, 'ld.item.cur.insertAtCaret("unsaved ");')])
    log, _, _ = boot("well2", "", None, reuse=(h, ed), steps=[(4000, FIRST), (500, "void 0;")])
    j = states(log).get("end", {})
    ok([x.get("text") for x in j.get("all", [])] == ["clean words\n", "unsaved disk words\n"], "W: after a restart both texts are as they were left", json.dumps(j.get("all"))[:300])
    ok([x.get("dirty") for x in j.get("all", [])] == [False, True] and all(x.get("banner") == "" for x in j.get("all", [])), "W: ... no banner", json.dumps(j.get("all"))[:300])
    ok(j.get("notices") == [], "W: ... and no notice", repr(j.get("notices")))


LOST, SAFE = "Your text could NOT be kept safe.", "Not saved yet \u2014 unsaved text is kept safe"


def case_x():
    f2 = doc_("x2.txt", "file two\n")
    log, _, ed = boot("twotabs", "", seeder([row("txa"), row("txb"), row("txc", f2)]), wrap_io=True, slow="backup|txa|die", steps=[(3000, FIRST),
        (900, 'ld.item.setTab(0); ld.item.cur.insertAtCaret("words of a");'), (2500, 'ld.item.setTab(1); ld.item.cur.insertAtCaret("words of b");'),
        (6500, 'ld.item.setTab(2); ld.item.cur.insertAtCaret("c ");'), (300, "w.dump('failed');"), (13000, "run('rm @T@/wrap-slow');"), (300, "void 0;")])
    st = states(log); a, b, c = (at(st.get("failed", {}), i) for i in range(3)); end = st.get("end", {})
    ok(a.get("status") == LOST, "X: the tab whose copy failed says so, also after another tab's copy landed", json.dumps(a))
    ok(b.get("status") == SAFE, "X: the tab whose copy landed says that it is kept", json.dumps(b))
    ok(c.get("status", "").endswith("x2.txt"), "X: a named file's tab shows its file", json.dumps(c))
    ok(at(end, 0).get("status") == SAFE and bufs(ed).get("txa") == "words of a", "X: the failed copy is tried again without a key pressed, lands, and the tab says so", json.dumps(at(end, 0)) + repr(bufs(ed)))
    ok(len([n for n in end.get("notices", []) if "did not work" in n]) == 1, "X: the failure is said once", repr(end.get("notices")))


def case_y():
    f1 = doc_("y1.txt", "start\n")
    log, _, ed = boot("savedafter", "", seeder([row("ty1", f1), row("ty2")]), wrap_io=True, slow="backup||die", steps=[(3000, FIRST),
        (7500, 'ld.item.setTab(0); ld.item.cur.insertAtCaret("new ");'), (300, "w.dump('failed');"), (7500, "ld.item.setTab(0); ld.item.cur.save(false, null);"),
        (300, "w.dump('saved');"), (900, "ld.item.closeTab(0, false);"), (300, "w.dump('one');"), (6500, "ld.item.closeTab(0, false);"), (300, "w.words = ld.item.statusWords;")])
    st = states(log); end = st.get("end", {})
    ok(at(st.get("failed", {}), 0).get("status") == LOST, "Y: the failed copy is said", json.dumps(st.get("failed", {}).get("all")))
    ok(disk(f1) == "new start\n" and at(st.get("saved", {}), 0).get("status", "").endswith("y1.txt"), "Y: once saved, the tab shows its file again", json.dumps(st.get("saved", {}).get("all")))
    ok(at(st.get("one", {}), 0).get("status") not in (LOST, SAFE), "Y: an empty tab promises nothing while copies fail, and speaks of no loss", json.dumps(st.get("one", {}).get("all")))
    ok(end.get("count") == 0 and end.get("words", LOST) not in (LOST, ""), "Y: with every tab closed no loss is spoken of", json.dumps(end)[:300])


def main():
    only = sys.argv[2:]
    if not only or "AM" in only: first_cases()
    for k in "nopqrstuvwxy":
        if not only or k.upper() in only: globals()["case_" + k]()
    print("test_t0246_editor_keeps_text: " + ("PASS" if not BAD else "FAIL %d" % len(BAD)))
    shutil.rmtree(RUN, ignore_errors=True)
    sys.exit(1 if BAD else 0)


def first_cases():
    io = QS / "editor-io.py"
    # ── A: a tab restored onto an unreadable file must never write over it ──────────────────
    doc = RUN / "doc.txt"
    doc.write_text(REAL_WORDS)
    # the session row holds what the helper reported when the file was last open
    opened = json.loads(subprocess.run([sys.executable, "-I", "-B", str(io), "open", str(doc)],
                                       capture_output=True, text=True).stdout)
    rowa = {"id": "t9", "title": "doc.txt", "path": str(doc), "mtime": opened.get("mtime", 0),
            "enc": "utf-8", "eol": "lf", "cursor": 0, "scroll": 0}

    def seed_a(h, ed):
        (ed / "session.json").write_text(json.dumps({"tabs": [rowa], "current": 0, "untitledSeq": 0}))

    # the helper dies on open ONLY: the file stays readable and writable, so a save that is
    # wrongly allowed truly lands on disk (on the old code it did)
    drive = ('if (ld.item.cur) { ld.item.cur.insertAtCaret("x"); } ld.item.saveCur(false); '
             'Qt.callLater(function () { ld.item.saveCur(false); });')
    log, _, _ = boot("blanksave", drive, seed_a, wrap_io=True, dead="open")
    kept = doc.read_text() if doc.exists() else None
    ok(kept == REAL_WORDS, "A: the unreadable file keeps its words after typing and saving",
       "file now holds: " + repr(kept))
    j = states(log).get("end", {})
    ok(bool(j) and j.get("banner", "") not in ("", "none"), "A: the tab wears a banner instead of pretending",
       json.dumps(j)[:200] if j else "no state line")

    # ── B: an unreadable session must not be replaced by an empty one ──────────────────────
    broken = "{broken json, the editor never read this"

    def seed_b(h, ed):
        (ed / "session.json").write_text(broken)

    log2, _, ed2 = boot("sessover", "ld.item.saveSession();", seed_b)
    after = (ed2 / "session.json").read_text() if (ed2 / "session.json").exists() else None
    # nothing was opened or closed in this boot, so the only right move is to leave it alone
    ok(after == broken, "B: a session that could not be read is not overwritten",
       "session.json now holds: " + repr((after or "")[:160]))

    # ── C and D: unsaved buffers survive an unreadable restore ──────────────────────────────
    # C: an Untitled tab whose buffer can't be read must not let a keystroke overwrite the only copy.
    # D: a tab with a path AND unsaved changes, buffer unreadable but the file fine, must keep the
    #    buffer (not silently move it to discarded) and say so.
    ONLY_COPY = "the only copy of the unsaved words\n"
    doc2 = RUN / "doc2.txt"
    doc2.write_text("the disk words\n")
    o2 = json.loads(subprocess.run([sys.executable, "-I", "-B", str(io), "open", str(doc2)],
                                   capture_output=True, text=True).stdout)

    def seed_cd(h, ed):
        (ed / "session.json").write_text(json.dumps({"tabs": [
            {"id": "t7", "title": "Notes", "dirty": True},
            {"id": "t8", "title": "doc2.txt", "path": str(doc2), "mtime": o2.get("mtime", 0),
             "dirty": True, "enc": "utf-8", "eol": "lf"},
        ], "current": 0, "untitledSeq": 1}))
        bufs = ed / "buffers"; bufs.mkdir(mode=0o700)
        for bid in ("t7", "t8"):
            b = bufs / (bid + ".txt"); b.write_text(ONLY_COPY); b.chmod(0)

    log3, _, ed3 = boot("buffers", 'ld.item.setTab(0); if (ld.item.cur) ld.item.cur.insertAtCaret("x");',
                        seed_cd, drive2='if (ld.item.cur) { ld.item.cur.backupNow(true); }')
    b7 = ed3 / "buffers" / "t7.txt"; b8 = ed3 / "buffers" / "t8.txt"
    if b7.exists(): b7.chmod(0o644)
    if b8.exists(): b8.chmod(0o644)
    ok(b7.exists() and b7.read_text() == ONLY_COPY,
       "C: an Untitled tab's only copy survives typing over a failed restore",
       "buffers/t7.txt now holds: " + repr(b7.read_text() if b7.exists() else None))
    ok(b8.exists() and b8.read_text() == ONLY_COPY,
       "D: unsaved changes are not silently let go when the file itself reads",
       "buffers/t8.txt exists: " + str(b8.exists()))

    # ── E: a session read that merely DIED does not cost the old tabs ───────────────────────
    doc3 = RUN / "doc3.txt"
    doc3.write_text("an old friend\n")
    good = json.dumps({"tabs": [{"id": "t5", "title": "doc3.txt", "path": str(doc3),
                                 "mtime": 0, "enc": "utf-8", "eol": "lf"}],
                       "current": 0, "untitledSeq": 0})

    def seed_e(h, ed):
        (ed / "session.json").write_text(good)

    log4, _, ed4 = boot("deadread", "ld.item.newTab('');",
                        seed_e, drive2="ld.item.saveSession();", wrap_io=True, once=True)
    try:
        se = json.loads((ed4 / "session.json").read_text())
        paths = [str(x.get("path", "")) for x in (se.get("tabs") or [])]
    except Exception:
        se, paths = None, []
    ok(se is None or str(doc3) in paths,
       "E: the good session's tab is not lost to a helper that died once",
       "session tabs now: " + repr(paths))

    # ── F: a damaged session.json (and editor.json) with a good backup brings everything back ──
    KEPT_F = "the unsaved F words, from the backup session\n"
    docf = RUN / "docf.txt"; docf.write_text("recent file f\n")

    def seed_f(h, ed):
        (ed / "session.json.bak").write_text(json.dumps(
            {"tabs": [{"id": "tf6", "title": "Notes F", "dirty": True}], "current": 0, "untitledSeq": 1}))
        (ed / "session.json").write_text(broken)
        conf = h / ".config" / "nyxus" / "editor.json"
        (conf.parent / "editor.json.bak").write_text(json.dumps({"prefs": {}, "recent": [str(docf)]}))
        conf.write_text(broken)
        bufs = ed / "buffers"; bufs.mkdir(mode=0o700)
        (bufs / "tf6.txt").write_text(KEPT_F)

    log5, _, ed5 = boot("bakback", "void 0;", seed_f)
    j5 = states(log5).get("end", {})
    ok(j5.get("count", 0) == 1 and j5.get("all", [{}])[0].get("chars", -1) == len(KEPT_F),
       "F: the backup session's dirty tab is back, kept text and all", json.dumps(j5)[:240])
    ok(any("damaged" in n for n in j5.get("notices", [])),
       "F: the damage note is said, not swallowed", repr(j5.get("notices", []))[:240])
    ok(j5.get("recent", 0) >= 1, "F: the recent list from the backup is used, not emptied",
       "recent: " + str(j5.get("recent")))
    ok((ed5 / "buffers" / "tf6.txt").exists(), "F: the kept text stays in buffers/ (R1)")

    # ── G: a save frees only its OWN copy; typing gets copies of its own (finding 2, R1, R5) ──
    fg = RUN / "gdoc.txt"; fg.write_text("the disk words g\n")
    og = json.loads(subprocess.run([sys.executable, "-I", "-B", str(io), "open", str(fg)],
                                   capture_output=True, text=True).stdout)

    def seed_g(h, ed):
        (ed / "session.json").write_text(json.dumps({"tabs": [
            row("tg9", fg, dirty=True, m=og.get("mtime", 0))], "current": 0, "untitledSeq": 0}))
        bufs = ed / "buffers"; bufs.mkdir(mode=0o700)
        b = bufs / "tg9.txt"; b.write_text(ONLY_COPY); b.chmod(0)

    # snapshot buffers/ right before the save: the crash copy of the typed text must already be there
    snap_dir = "$HOME/.local/state/nyxus/editor"
    steps_g = [(2700, "ld.item.firstOpen();"),
               (3600, 'ld.item.setTab(0); ld.item.cur.insertAtCaret("NEW ");'),
               (1800, "run('cp -a %s/buffers %s/bufsnap');" % (snap_dir, snap_dir)),
               (2700, "ld.item.cur.save(false, null);"),
               (1800, "void 0;")]
    log6, _, ed6 = boot("ownsave", "", seed_g, steps=steps_g)
    bg = ed6 / "buffers" / "tg9.txt"
    if bg.exists(): bg.chmod(0o644)
    ok(bg.exists() and bg.read_text() == ONLY_COPY,
       "G: the unreadable kept copy is still in buffers/ after an unrelated good save (R1)",
       "buffers now: " + repr(sorted(x.name for x in (ed6 / "buffers").glob("*"))))
    snaps = [q for q in (ed6 / "bufsnap").glob("*.txt")] if (ed6 / "bufsnap").exists() else []
    copied = [q for q in snaps if q.name != "tg9.txt" and q.stat().st_mode & 0o400 and "NEW" in q.read_text()]
    ok(bool(copied), "G: what was typed got a crash copy under an id of its own (R5)",
       "snapshot held: " + repr(sorted(q.name for q in snaps)))
    ok(fg.read_text() == "NEW the disk words g\n", "G: the save itself landed",
       "file now holds: " + repr(fg.read_text()))

    # ── H: an unread tab restarts with its banner and still refuses a plain save (finding 4) ──
    fh = RUN / "hdoc.txt"; fh.write_text(REAL_WORDS)
    mh = fh.stat().st_mtime_ns // 1000
    fh.chmod(0)

    def seed_h(h, ed):
        (ed / "session.json").write_text(json.dumps({"tabs": [
            row("th9", fh, m=mh)], "current": 0, "untitledSeq": 0}))

    log7, h7, ed7 = boot("unreadtype", "", seed_h, steps=[
        (2700, "ld.item.firstOpen();"),
        (2700, 'ld.item.setTab(0); ld.item.cur.insertAtCaret("x");'),
        (2700, "ld.item.persistAll();"),
        (1800, "void 0;")])
    fh.chmod(0o644)
    log8, _, _ = boot("unreadtype2", "", None, reuse=(h7, ed7), steps=[
        (3600, "ld.item.firstOpen();"),
        (2700, "ld.item.setTab(0); ld.item.cur.save(false, null);"),
        (1800, "void 0;")])
    j8 = states(log8).get("end", {})
    ok(j8.get("banner", "") == "unread",
       "H: the unread banner survives the restart with the tab (R2)", json.dumps(j8)[:240])
    ok(fh.read_text() == REAL_WORDS,
       "H: a plain save after the restart still refuses to write over the unseen file (R3)",
       "file now holds: " + repr(fh.read_text()))

    # ── I: a file that reads again is never loaded over typed text (findings 3 and 6, R4) ──
    fi = RUN / "idoc.txt"; fi.write_text(REAL_WORDS)
    mi = fi.stat().st_mtime_ns // 1000
    fi.chmod(0)

    def seed_i(h, ed):
        (ed / "session.json").write_text(json.dumps({"tabs": [
            row("ti9", fi, m=mi)], "current": 0, "untitledSeq": 0}))

    log9, _, _ = boot("readagain", "", seed_i, steps=[
        (2700, "ld.item.firstOpen();"),
        (2700, 'ld.item.setTab(0); ld.item.cur.insertAtCaret("mine");'),
        (1800, "run('chmod 644 %s');" % fi),
        (1800, "ld.item.cur.checkDisk();"),
        (2700, "ld.item.cur.reload();"),
        (1800, "void 0;")])
    j9 = states(log9).get("end", {})
    ok(j9.get("chars", -1) == 4 and (j9.get("all", [{}])[0].get("text") == "mine"),
       "I: neither checkDisk nor Try again loads the file over the typed text (R4)", json.dumps(j9)[:240])
    ok(j9.get("banner", "") == "canread",
       "I: the banner says the file reads again and offers it beside", json.dumps(j9)[:200])

    # ── J: retried kept text comes back BESIDE typed text; a clean empty Untitled row is quiet ──
    ONLY_J = "the kept words of J\n"

    def seed_j(h, ed):
        (ed / "session.json").write_text(json.dumps({"tabs": [
            {"id": "tj7", "title": "Notes J", "dirty": True},
            {"id": "tz7", "title": "Untitled", "dirty": False},
        ], "current": 0, "untitledSeq": 2}))
        bufs = ed / "buffers"; bufs.mkdir(mode=0o700)
        b = bufs / "tj7.txt"; b.write_text(ONLY_J); b.chmod(0)

    log10, _, ed10 = boot("retrybeside", "", seed_j, steps=[
        (2700, "ld.item.firstOpen();"),
        (2700, 'ld.item.setTab(0); ld.item.cur.insertAtCaret("typed here");'),
        (1800, "run('chmod 644 $HOME/.local/state/nyxus/editor/buffers/tj7.txt');"),
        (2700, "ld.item.setTab(0); ld.item.cur.retryRestore();"),
        (1800, "void 0;")])
    j10 = states(log10).get("end", {})
    texts = [t.get("text", "") for t in j10.get("all", [])]
    ok("typed here" in texts and any(t.startswith("the kept words of J") for t in texts),
       "J: the kept text comes back in a tab of its own, the typed text stays (R4)", json.dumps(j10)[:300])
    ok(not any("no longer kept" in n for n in j10.get("notices", [])),
       "J: an empty clean Untitled row asks for no restore and fires no false notice (finding 7)",
       repr(j10.get("notices", []))[:240])
    bj = ed10 / "buffers" / "tj7.txt"
    ok(disk(bj) == ONLY_J,
       "J: the kept copy stays in buffers/ until it is truly saved or dropped (R1)")

    # ── K: R7 — a late session's dirty row whose file is open already is never orphaned ──
    KEPT_S = "the kept words of the same file\n"
    fs = RUN / "sdoc.txt"; fs.write_text("disk same\n")

    def seed_k(h, ed):
        (ed / "session.json").write_text(json.dumps({"tabs": [
            row("ts7", fs, dirty=True)], "current": 0, "untitledSeq": 0}))
        bufs = ed / "buffers"; bufs.mkdir(mode=0o700)
        (bufs / "ts7.txt").write_text(KEPT_S)

    log11, _, ed11 = boot("latemerge", "", seed_k, wrap_io=True, once=True, steps=[
        (8100, "ld.item.openPath('%s');" % fs),
        (2700, "ld.item.persistAll();"),
        (1800, "void 0;")])
    j11 = states(log11).get("end", {})
    k_texts = [t.get("text", "") for t in j11.get("all", [])]
    ok(j11.get("count", 0) == 2 and any(t.startswith(KEPT_S.strip()[:20]) for t in k_texts),
       "K: the old row's kept text is back in a tab of its own beside the open file (R7)", json.dumps(j11)[:300])
    try:
        sk = json.loads((ed11 / "session.json").read_text())
        kolds = [str(x.get("keptOld", "")) for x in (sk.get("tabs") or [])]
    except Exception:
        kolds = []
    ok("ts7" in kolds, "K: the written session still answers for the kept copy (keptOld)",
       "keptOld fields: " + repr(kolds))

    # ── L: orphaned kept text is offered back once; declining leaves it and records it ──
    ORPH = "orphan words here\n"

    def seed_l(h, ed):
        bufs = ed / "buffers"; bufs.mkdir(mode=0o700)
        (bufs / "orphx.txt").write_text(ORPH)

    log12, h12, ed12 = boot("orphan", "", seed_l, steps=[
        (3600, "ld.item.firstOpen();"),
        (900, "dump('offered');"),
        (2700, "ld.item.closeTab(0, true);"),
        (1800, "void 0;")])
    st12 = states(log12)
    jo = st12.get("offered", {})
    ok(jo.get("count", 0) == 1 and jo.get("all", [{}])[0].get("text", "").startswith("orphan words"),
       "L: the orphaned kept text is offered back as a dirty tab", json.dumps(jo)[:240])
    ok(any("Unsaved text from an earlier session." in n for n in st12.get("end", {}).get("notices", [])),
       "L: the one orphan notice is said", repr(st12.get("end", {}).get("notices", []))[:240])
    ok((ed12 / "buffers" / "orphx.txt").exists(),
       "L: declining leaves the kept copy in buffers/ (R1)")
    try:
        offered = json.loads((ed12 / "orphans-offered.json").read_text())
    except Exception:
        offered = None
    ok(isinstance(offered, list) and "orphx" in offered,
       "L: the declined id is recorded in orphans-offered.json", repr(offered))
    log13, _, _ = boot("orphan2", "", None, reuse=(h12, ed12), steps=[
        (3600, "ld.item.firstOpen();"),
        (1800, "void 0;")])
    j13 = states(log13).get("end", {})
    ok(j13.get("count", 0) == 0 and not any("earlier session" in n for n in j13.get("notices", [])),
       "L: it is offered only ONCE — the next start is quiet", json.dumps(j13)[:240])

    # ── M: healthy use is untouched — open, edit, save, close, restart (R8) ──
    fm = RUN / "mdoc.txt"; fm.write_text("hello\n")

    def seed_m(h, ed):
        pass

    log14, h14, ed14 = boot("healthy", "", seed_m, steps=[
        (1800, "ld.item.firstOpen();"),
        (2700, "ld.item.openPath('%s');" % fm),
        (1800, 'ld.item.cur.insertAtCaret("hi ");'),
        (2700, "ld.item.cur.save(false, null);"),
        (900, "dump('saved');"),
        (1800, "ld.item.closeTab(0, false);"),
        (900, "void 0;")])
    st14 = states(log14)
    jm = st14.get("saved", {})
    je = st14.get("end", {})
    ok(fm.read_text() == "hi hello\n", "M: the save landed", repr(fm.read_text()))
    ok(jm.get("banner", "") == "" and all(t.get("banner", "") == "" for t in jm.get("all", [])),
       "M: no banner ever appears in healthy use (R8)", json.dumps(jm)[:240])
    stray = [n for n in je.get("notices", []) if n and not n.startswith("Saved")]
    ok(not stray and je.get("count", 0) == 0,
       "M: no notice beyond the save's own, and the close is silent (R8)", repr(je.get("notices", [])))
    log15, _, _ = boot("healthy2", "", None, reuse=(h14, ed14), steps=[
        (3600, "ld.item.firstOpen();"),
        (1800, "void 0;")])
    j15 = states(log15).get("end", {})
    ok(j15.get("count", 0) == 0 and j15.get("notices", []) == [] and j15.get("recent", 0) >= 1,
       "M: the restart is exactly as quiet as ship (R8)", json.dumps(j15)[:240])


main()
