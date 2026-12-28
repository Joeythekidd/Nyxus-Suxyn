#!/usr/bin/env python3
"""T-0270, Help: the real window, drawn without a compositor (Qt's offscreen screen) and judged by what is SHOWN.

The home page leads with the book: its number of pages, one spine for each page in its part, the ones read lately lit. The
shortcuts page draws a keyboard whose lit keys are the chosen shortcut's. A page says which one of how many it is, lists its
headings and the other pages of its part. No word is cut at the window's own size or in a wide one, and every place the home
page could lead to is still there.

The book and the helper are the real ones; the home is a temporary one; the desktop's shortcuts are three made up here.

    python3 -I -B tests/test_t0270_help_shown.py TREE
"""
import json, os, pathlib, re, shutil, subprocess, sys, tempfile
from concurrent.futures import ThreadPoolExecutor

QS = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else pathlib.Path(__file__).resolve().parents[1]).resolve()
BASE = pathlib.Path(os.environ.get("NYX_TEST_TMP", pathlib.Path.home() / ".nyx-test" / "tmp"))
BASE.mkdir(parents=True, exist_ok=True)
RUN = pathlib.Path(tempfile.mkdtemp(prefix="t0270-", dir=BASE))
sys.stdout.reconfigure(line_buffering=True)
BAD = []

BINDS = [{"modmask": m, "key": k, "keycode": 0, "submap": "", "dispatcher": d, "arg": a}
         for m, k, d, a in ((64, "Q", "killactive", ""), (64, "F", "fullscreen", "0"), (65, "C", "centerwindow", ""))]
SCREEN = {"synchronousWindowSystemEvents": False, "windowFrameMargins": False,
          "screens": [{"name": "A", "x": 0, "y": 0, "width": 2400, "height": 1500, "logicalDpi": 96, "logicalBaseDpi": 96, "dpr": 1}]}

PROBE = r"""import Quickshell
import QtQuick
ShellRoot {
    id: root
    property var steps: STEPS
    property int at: -1
    property int waited: 0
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
        function words() { return all().filter(function (x) { return x.text !== undefined && x.contentWidth !== undefined && x.truncated !== undefined && String(x.text).trim() !== ""; }); }
        function cut() { return words().filter(function (x) { return x.truncated && (x.implicitWidth > x.width + 0.5 || x.lineCount > 1); }).map(function (x) { return String(x.text); }); }
        // the largest figure on show
        function figure() { var w = words().filter(function (x) { return /^\d+$/.test(String(x.text)); }).sort(function (a, b) { return b.font.pixelSize - a.font.pixelSize; })[0]; return w && w.font.pixelSize >= 40 ? Number(w.text) : null; }
        function spines() { return all().filter(function (x) { return x.modelData !== undefined && x.modelData && x.modelData.slug !== undefined && x.on !== undefined && x.children.length > 0 && x.children[0].border !== undefined && x.width < 60; }); }
        function lit() { return spines().filter(function (x) { return x.children[0].color.a > 0.6; }).map(function (x) { return x.modelData.slug; }).sort(); }
        function keys() { return all().filter(function (x) { return x.use !== undefined && x.on !== undefined && x.modelData !== undefined && x.modelData.length === 2; }); }
        function keysLit() { return keys().filter(function (x) { return x.children[0].color.a > 0.6; }).map(function (x) { return x.modelData[0]; }).sort(); }
        function press(name) { var x = all().filter(function (i) { return i.Accessible !== undefined && String(i.Accessible.name) === name; })[0]; if (!x) return false; x.Accessible.pressAction(); return true; }
    }
    function next() {
        at++; waited = 0;
        if (at >= steps.length) { Qt.quit(); return; }
        if (at === 0) { Bus.helpOpen = true; ld.active = true; }
        poll.acted = false; poll.restart();
    }
    Timer {
        id: poll; interval: 80; repeat: true
        property bool acted: false
        onTriggered: {
            root.waited += 80;
            var s = root.steps[root.at], fact;
            if (!ld.item || ld.item.topics === undefined || ld.item.topics.length === 0) { if (root.waited > 9000) { console.log("NOBOOK"); Qt.quit(); } return; }
            if (!poll.acted) { poll.acted = true; try { if (s.act) root.run(s.act); } catch (e) { console.log("ACTFAIL " + s.name + ": " + e); } return; }
            try { fact = JSON.stringify(root.run("return " + s.fact)); } catch (e) { fact = "FACTFAIL " + e; }
            var out = look.words().map(function (x) { return String(x.text).replace(/\n/g, " ").trim(); });
            var there = s.until.every(function (u) { return out.indexOf(u) >= 0; });
            if (!(there && fact === JSON.stringify(s.want) && root.waited >= 500) && root.waited < 6000) return;
            poll.stop();
            console.log("SHOWN\u001f" + s.name + "\u001f" + fact + "\u001f" + out.join("\u001f"));
            root.next();
        }
    }
    Timer { interval: 300; running: true; onTriggered: root.next() }
}
"""


def ok(cond, what, detail=""):
    print(("  ok   " if cond else "  FAIL ") + what + ("" if cond or not detail else "\n         " + str(detail)[:700]))
    if not cond:
        BAD.append(what)


def step(name, fact, want, act="", until=()):
    return dict(name=name, act=act, until=list(until), fact=fact, want=want)


def pages(k):
    return [
        step(k + "-book", "[look.figure()===app.topics.length, look.spines().length===app.topics.length]", [True, True], "", ["Start here", "What's new", "Keyboard shortcuts", "Something is wrong", "Take the tour", "Run the welcome again", "Next tip"]),
        step(k + "-lately", "look.lit()", ["notes-app", "screenshots"]),
        step(k + "-shelf", "app.shelf.every(function(s){return look.words().some(function(w){return String(w.text)===(s.name||s[0]||s.title);});})", True),
        step(k + "-home-words", "look.cut()", []),
        step(k + "-keys", "look.figure()", 3, "app.go('@keys');"),
        step(k + "-key", "look.keysLit()", ["Q", "Super"], "app.keySel=app.keyRows.findIndex(function(b){return /Q$/.test(b.keys||'');});"),
        step(k + "-other-key", "look.keysLit()", ["F", "Super"], "app.keySel=app.keyRows.findIndex(function(b){return /F$/.test(b.keys||'');});"),
        step(k + "-keys-words", "look.cut()", []),
        step(k + "-page", "look.cut()", [], "app.go('files-app')", ["Files"]),
    ] + ([] if k == "own" else [
        step("wide-where", "[look.figure()===app.bookAt+1, look.lit()]", [True, ["files-app"]], "", ["Getting around", "USB sticks", "Quick look"]),
        step("wide-kin", "app.slug", "files-quicklook", "look.press('Quick look')")])


def start(key, size):
    tree, b, h, x = (RUN / (p + key) for p in ("t-", "b-", "h-", "x-"))
    shutil.copytree(QS, tree, ignore=shutil.ignore_patterns("__pycache__", "*.bak*", ".git", "tests"))
    for d in (b, h / ".config/nyxus", x):
        d.mkdir(parents=True)
    x.chmod(0o700)
    for n in "hyprctl notify-send gio xdg-open systemctl pkexec sudo curl".split():
        (b / n).write_text("#!/bin/sh\n" + ('[ "$1" = binds ] && exec /usr/bin/cat "%s"\n' % (RUN / "binds.json") if n == "hyprctl" else "") + "exit 1\n"); (b / n).chmod(0o755)
    (h / ".config/nyxus/settings.json").write_text(json.dumps({"schema_version": 5, "look_set": "ice", "help_bookmarks": '["files-app"]', "help_recent": '["screenshots","notes-app"]'}))
    if size:
        f = tree / "Help.qml"; s = f.read_text()
        for n, v in zip(("Width", "Height"), size):
            s, c = re.subn(r"(?m)^    implicit%s: \d+$" % n, "    implicit%s: %d" % (n, v), s, count=1); assert c == 1, "the window's own size is written elsewhere now"
        f.write_text(s)
    (tree / "qs-probe-t0270.qml").write_text(PROBE.replace("STEPS", json.dumps(pages(key))), encoding="utf-8")
    env = {"LANG": "C.UTF-8", "QML_XHR_ALLOW_FILE_READ": "1", "PATH": "%s:/usr/bin" % b, "HOME": str(h), "XDG_RUNTIME_DIR": str(x), "TMPDIR": str(x),
           "PYTHONDONTWRITEBYTECODE": "1", "NYXUS_BIN_DIR": str(b), "NYXUS_LOOK": "ice", "QT_QUICK_BACKEND": "software", "QT_QPA_PLATFORM": "offscreen:configfile=%s" % (RUN / "screen.json"),
           "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/t0270", "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent/t0270"}
    p = subprocess.run(["timeout", "-k", "5", "90", "/usr/bin/qs", "-p", str(tree / "qs-probe-t0270.qml")], env=env, capture_output=True, text=True)
    return re.sub(r"\x1b\[[0-9;]*m", "", p.stdout + p.stderr)


def judge(key, log):
    print("== " + key)
    seen = {}
    for line in log.splitlines():
        if "SHOWN\x1f" in line:
            f = line.split("SHOWN\x1f", 1)[1].split("\x1f"); seen[f[0]] = (f[1], f[2:])
    for s in pages(key):
        if s["name"] not in seen:
            ok(False, s["name"] + ": the step was reached", log[-600:]); continue
        fact, words = seen[s["name"]]
        lack = [u for u in s["until"] if u not in words]
        ok(not lack, s["name"] + ": its words are shown", "missing %s in %s" % (lack, words))
        ok(fact == json.dumps(s["want"], separators=(",", ":"), ensure_ascii=False), "%s: %s" % (s["name"], json.dumps(s["want"], ensure_ascii=False)), fact)
    wrong = [l for l in log.splitlines() if re.search(r"Help\.qml.*(TypeError|ReferenceError|Unable to assign|Binding loop|is not a)|ACTFAIL|NOBOOK", l)]
    ok(not wrong, key + ": the window's own file runs without an error", "\n".join(wrong[:4]))


try:
    if not os.path.exists("/usr/bin/qs"):
        print("SKIP: quickshell is not installed"); sys.exit(0)
    (RUN / "binds.json").write_text(json.dumps(BINDS)); (RUN / "screen.json").write_text(json.dumps(SCREEN))
    with ThreadPoolExecutor(2) as pool:
        runs = [(k, pool.submit(start, k, z)) for k, z in (("own", None), ("wide", (1920, 1200)))]
    for k, r in runs:
        judge(k, r.result())
finally:
    shutil.rmtree(RUN, ignore_errors=True)
print("%d failed" % len(BAD))
sys.exit(1 if BAD else 0)
