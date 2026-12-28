#!/usr/bin/env python3
"""T-0276, Help: what the window says when its helper fails, judged by what is SHOWN.

A list, a search, a page or the shortcuts that cannot be read say so, never "nothing there" and never a nought; a helper that
hangs is given up; one that is not there at all counts as failed; another try brings everything back. A page's answer that
comes after going Home changes nothing there, and the text of the page before never stands under the name of the next one.

The window is the real one, drawn without a compositor (Qt's offscreen screen). In front of the real helper stands a program
that dies, hangs, talks nonsense or takes its time, for each question on its own. The home is a temporary one.

    python3 -I -B tests/test_t0276_help_faults.py TREE
"""
import json, os, pathlib, re, shutil, subprocess, sys, tempfile

QS = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else pathlib.Path(__file__).resolve().parents[1]).resolve()
BASE = pathlib.Path(os.environ.get("NYX_TEST_TMP", pathlib.Path.home() / ".nyx-test" / "tmp"))
BASE.mkdir(parents=True, exist_ok=True)
RUN = pathlib.Path(tempfile.mkdtemp(prefix="t0276-", dir=BASE))
sys.stdout.reconfigure(line_buffering=True)
BAD = []

BINDS = [{"modmask": 64, "key": k, "keycode": 0, "submap": "", "dispatcher": d, "arg": ""} for k, d in (("Q", "killactive"), ("P", "pin"))]
SCREEN = {"synchronousWindowSystemEvents": False, "windowFrameMargins": False,
          "screens": [{"name": "A", "x": 0, "y": 0, "width": 2400, "height": 1500, "logicalDpi": 96, "logicalBaseDpi": 96, "dpr": 1}]}
# python3 as the window finds it: $2 is the question; $ST/<question> says how it goes wrong
STAND_IN = r"""#!/bin/sh
case "$(/usr/bin/cat "$ST/$2" 2>/dev/null)" in
  dead) echo boom >&2; exit 1;;
  junk) echo '{"ok": tru'; exit 0;;
  hang) exec /usr/bin/sleep 60;;
  slow) /usr/bin/sleep 0.4;;
  late) /usr/bin/sleep 6;;
esac
exec /usr/bin/python3 "$@"
"""
PROBE = r"""import Quickshell
import Quickshell.Io
import QtQuick
ShellRoot {
    id: root
    property var steps: STEPS
    property int at: -1
    property int waited: 0
    property bool acted: false
    LazyLoader { id: ld; source: Qt.resolvedUrl("Help.qml") }
    function run(js) { return new Function("app", "Bus", "look", js)(ld.item, Bus, look); }
    QtObject {
        id: look
        function every(it, out) {
            if (!it || it.visible === false || it.opacity === 0) return out;
            out.push(it);
            for (var i = 0; i < it.children.length; ++i) every(it.children[i], out);
            return out;
        }
        function all() { return every(ld.item.contentItem, []); }
        function words() { return all().filter(function (x) { return x.text !== undefined && x.contentWidth !== undefined && String(x.text).trim() !== ""; }).map(function (x) { return String(x.text).replace(/\u009C.*/, "").replace(/\s+/g, " ").trim(); }); }          // the long form of a text that has a short one too
        // the button that says this, pressed
        function press(name) { var x = all().filter(function (i) { return i.clicked !== undefined && i.text === name; })[0]; if (!x) throw "no button " + name; x.clicked(); }
    }
    Process { id: put; onExited: { root.waited = 0; root.acted = false; poll.restart(); } }
    function next() {
        at++;
        if (at >= steps.length) { Qt.quit(); return; }
        put.command = ["/bin/sh", "-c", "PATH=/usr/bin; " + (steps[at].sh || "true")]; put.running = true;
    }
    Timer {
        id: poll; interval: 80; repeat: true
        onTriggered: {
            var s = root.steps[root.at], fact = null;
            root.waited += 80;
            if (root.at === 0) { Bus.helpOpen = true; ld.active = true; }
            if (!ld.item) { if (root.waited > 15000) Qt.quit(); return; }
            if (!root.acted) { root.acted = true; root.waited = 0; try { if (s.act) root.run(s.act); } catch (e) { console.log("ACTFAIL " + s.name + ": " + e); } return; }
            try { if (s.fact) fact = root.run("return " + s.fact); } catch (e) { fact = "FACTFAIL " + e; }
            var out = look.words();
            var there = s.until.every(function (u) { return out.indexOf(u) >= 0; }) && !s.no.some(function (u) { return out.indexOf(u) >= 0; });
            if (root.waited < s.settle || !(there && (!s.fact || JSON.stringify(fact) === JSON.stringify(s.want))) && root.waited < s.limit) return;
            poll.stop();
            console.log("SHOWN" + JSON.stringify({ name: s.name, fact: fact, words: out }) + "NWOHS");
            root.next();
        }
    }
    Timer { interval: 300; running: true; onTriggered: root.next() }
}
"""


def ok(cond, what, detail=""):
    print(("  ok   " if cond else "  FAIL ") + what + ("" if cond or not detail else "\n         " + str(detail)[:900]))
    if not cond:
        BAD.append(what)


def step(name, sh="", act="", until=(), no=(), fact=None, want=None, settle=300, limit=6000):
    return dict(name=name, sh=sh, act=act, until=list(until), no=list(no), fact=fact, want=want, settle=settle, limit=limit)


says = lambda op, how: 'echo %s > "$ST/%s"' % (how, op)
well = lambda *ops: "; ".join('rm -f "$ST/%s"' % o for o in ops)
GIVEN_UP = 16000
NONE = "Nothing in the book matches"
STEPS = [
    # the list of pages
    step("list-dead", says("list", "dead"), "", ["The book could not be read", "The pages could not be listed", "Something is wrong"], ["0 parts"], "[app.topics.length, app.slug]", [0, "@home"]),
    step("list-nought", "", "", [], ["0 pages · search on the left, or pick a place to start"]),
    step("list-again", well("list"), "look.press('Try again');", ["The apps in this book"], ["The book could not be read", "The pages could not be listed"], "app.topics.length>20", True),
    step("list-then-junk", says("list", "junk"), "app.refresh();", ["The list of pages could not be read again. This is the one read before."], [], "app.topics.length>20", True),
    # a page
    step("late-answer", well("list") + ";" + says("page", "slow"), "app.go('files-app'); app.go('@home');", ["How can we help?"], [], "[app.slug, app.pageTitle, app.subtitleText]", ["@home", "Home", "Home"], settle=2500),
    step("late-answer-keys", "", "app.go('files-app'); app.go('@keys');", [], [], "[app.slug, app.pageTitle]", ["@keys", "Keyboard shortcuts"], settle=2500),
    step("page-dead", says("page", "dead"), "app.go('files-app');", ["This page could not be read"], [], "[app.pageTitle, app.recent.indexOf('files-app')]", ["Files", -1]),
    step("page-again", well("page"), "look.press('Try again');", [], ["This page could not be read"], "[app.pageTitle, app.body.length>200, app.recent[0]]", ["Files", True, "files-app"]),
    step("page-hangs", says("page", "hang"), "app.go('notes-app');", ["Reading the page…"], [], "[app.body, app.pageTitle===app.titleOf('notes-app')]", ["", True], limit=5000),
    step("page-given-up", "", "", ["This page could not be read"], ["Reading the page…"], limit=GIVEN_UP),
    step("page-gone", well("page"), "app.go('no-such-page');", ["The book has no such page"], ["This page could not be read"]),
    step("page-read-before", "", "app.go('files-app');", [], [], "app.body.length>200", True),
    step("page-then-junk", says("page", "junk"), "app.openSlug('files-app');", ["This page could not be read again. What you see was read before."], [], "app.body.length>200", True),
    # the search
    step("search-dead", well("page") + ";" + says("search", "dead"), "app.query='wi-fi';", ["The search did not work"], [NONE], settle=1500),
    step("search-again", well("search"), "look.press('Try again');", [], ["The search did not work", NONE], "app.hits.length>0", True),
    step("search-hangs", says("search", "hang"), "app.query='bluetooth';", ["Searching…"], [NONE], "app.hits.length", 0, settle=1500),
    step("search-given-up", "", "", ["The search did not work"], [NONE], limit=GIVEN_UP),
    step("search-nothing", well("search"), "app.query='qqzzxx';", [NONE], ["The search did not work"]),
    # the shortcuts
    step("keys-dead", says("binds", "dead"), "app.query=''; app.go('@home'); app.go('@keys');", ["The shortcuts could not be read"], ["0 shortcuts, read live from the desktop"], settle=1200),
    step("keys-again", well("binds"), "app.go('@home'); app.go('@keys');", ["2 shortcuts, read live from the desktop"], ["The shortcuts could not be read"]),
    step("keys-hang", says("binds", "hang"), "app.go('@home'); app.go('@keys');", ["The shortcuts could not be read"], ["2 shortcuts, read live from the desktop"], limit=GIVEN_UP),
    # the list of pages answers while the shortcuts are being read: they are not asked a second time, so "Reading…" ends when it should
    step("keys-well", well("binds"), "app.go('@home'); app.go('@keys');", ["2 shortcuts, read live from the desktop"], ["The shortcuts could not be read"]),
    step("keys-asked-once", says("list", "late") + ";" + says("binds", "hang"), "app.go('@home'); app.refresh(); app.go('@keys');", ["The shortcuts could not be read"], ["2 shortcuts, read live from the desktop"], settle=1000, limit=15000),
    # saving a page
    step("save-dead", well("binds", "list") + ";" + says("export", "dead"), "app.go('files-app'); app.exportPage('txt');", ["Could not save the page."]),
    # the helper is not there at all
    step("no-helper", 'rm "$BIN/python3"', "app.go('notes-app');", ["This page could not be read"]),
    step("no-helper-search", "", "app.query='sound';", ["The search did not work"], [NONE], settle=1500),
]


def start():
    tree, b, st, h, x = (RUN / p for p in ("tree", "b", "st", "h", "x"))
    shutil.copytree(QS, tree, ignore=shutil.ignore_patterns("__pycache__", "*.bak*", ".git", "tests"))
    for d in (b, st, h / ".config/nyxus", x):
        d.mkdir(parents=True)
    x.chmod(0o700)
    (RUN / "binds.json").write_text(json.dumps(BINDS)); (RUN / "screen.json").write_text(json.dumps(SCREEN))
    for n in "python3 hyprctl notify-send gio xdg-open systemctl pkexec sudo curl wl-copy".split():
        (b / n).write_text(STAND_IN if n == "python3" else "#!/bin/sh\n" + ('[ "$1" = binds ] && exec /usr/bin/cat "%s"\n' % (RUN / "binds.json") if n == "hyprctl" else "") + "exit 1\n")
        (b / n).chmod(0o755)
    (h / ".config/nyxus/settings.json").write_text(json.dumps({"schema_version": 5, "look_set": "ice"}))
    (tree / "qs-probe-t0276.qml").write_text(PROBE.replace("STEPS", json.dumps(STEPS)), encoding="utf-8")
    # only the stand-ins are on the path, so that a helper can be missing
    env = {"LANG": "C.UTF-8", "QML_XHR_ALLOW_FILE_READ": "1", "PATH": str(b), "BIN": str(b), "ST": str(st), "HOME": str(h), "XDG_RUNTIME_DIR": str(x), "TMPDIR": str(x),
           "PYTHONDONTWRITEBYTECODE": "1", "NYXUS_BIN_DIR": str(b), "NYXUS_LOOK": "ice", "QT_QUICK_BACKEND": "software", "QT_QPA_PLATFORM": "offscreen:configfile=%s" % (RUN / "screen.json"),
           "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/t0276", "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent/t0276"}
    p = subprocess.run(["/usr/bin/timeout", "-k", "5", "240", "/usr/bin/qs", "-p", str(tree / "qs-probe-t0276.qml")], env=env, capture_output=True, text=True)
    return re.sub(r"\x1b\[[0-9;]*m", "", p.stdout + p.stderr)


try:
    if not os.path.exists("/usr/bin/qs"):
        print("SKIP: quickshell is not installed"); sys.exit(0)
    log = start()
    seen = {j["name"]: j for j in (json.loads(m) for m in re.findall(r"SHOWN(\{.*?\})NWOHS", log))}
    for s in STEPS:
        j = seen.get(s["name"])
        if not j:
            ok(False, s["name"] + ": the step was reached", log[-900:]); continue
        for u in s["until"]:
            ok(u in j["words"], "%s: says %r" % (s["name"], u), j["words"])
        for u in s["no"]:
            ok(u not in j["words"], "%s: does not say %r" % (s["name"], u))
        if s["fact"]:
            ok(j["fact"] == s["want"], "%s: %s" % (s["name"], json.dumps(s["want"])), json.dumps(j["fact"]))
    wrong = [l for l in log.splitlines() if re.search(r"(Help|HelperAsk)\.qml.*(TypeError|ReferenceError|Unable to assign|Binding loop|is not a)|ACTFAIL", l)]
    ok(not wrong, "the window's own files run without an error", "\n".join(wrong[:4]))
finally:
    shutil.rmtree(RUN, ignore_errors=True)
print("%d failed" % len(BAD))
sys.exit(1 if BAD else 0)
