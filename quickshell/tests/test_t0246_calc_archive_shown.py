#!/usr/bin/env python3
"""T-0246, Calculator and Archive: both real windows, opened in a headless cage, judged by what is SHOWN and by the files
that are left on the disk.

Calculator  a saved history that cannot be read is said for as long as it is so, and is never written over by a mode change;
            before a sum or a stored value of the person's own is saved, the unread file is put aside under a name of its own;
            graphs and Date mode really come back; a failed rates update says the helper's own sentence and keeps the rates that
            were there; an empty or useless paste says why nothing happened. In the small window (400x720) and in the smallest
            (380x640) no word is cut, a sentence never pushes HISTORY and COPY away, and the line about the rates is never
            behind the keys.
Archive     an "extract here" asked for while another archive is still opening is done, and only that one; one that belonged to
            an archive that did not open never happens to the next one; "back" pressed twice goes one step further out and never
            leaves an archive that calls itself its own inside; going into or out of an inner archive that does not open changes
            nothing; a copy in this app's cache is never changed, whatever fails around it; a dead helper is said, never shown as
            an empty list. The floor of the window shows a file that can be shown and what is inside, and gives way to a long
            list; the picture of a file stands straight once it is read.

Nothing real is asked: the rates helper (it would go to the network), wl-paste, the file chooser and the openers are stand-ins;
the archive helper is the real one, on archives made here, except where a step makes it fail. The home is a temporary one.
A window that cannot be drawn FAILS this test. Only the small windows are left out, and said so, where wlr-randr is missing.

    python3 -I -B tests/test_t0246_calc_archive_shown.py TREE [new|broken|stuck|date|small|smallest|archive|inner]     T0246_SHOTS=dir keeps pictures

Three windows run at the same time, under one hold of the window lane (NYX_HEAVY_LOCK).
"""
import fcntl, json, os, pathlib, re, shutil, subprocess, sys, tempfile, zipfile
from concurrent.futures import ThreadPoolExecutor

QS = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else pathlib.Path(__file__).resolve().parents[1]).resolve()
ONLY = sys.argv[2:]
SHOTS = os.environ.get("T0246_SHOTS", "")
BASE = pathlib.Path(os.environ.get("NYX_TEST_TMP", pathlib.Path.home() / ".nyx-test" / "tmp"))
BASE.mkdir(parents=True, exist_ok=True)
RUN = pathlib.Path(tempfile.mkdtemp(prefix="t0246-", dir=BASE))
SEP = "\u001f"

# A stand-in answers from the file $ST/<key>: its first line is the exit code or "hang", the rest is what it prints. The
# archive helper is the real one unless there is such a file; everything else without one dies without a word. A file that is taken away while a helper hangs on it lets the real one go on.
STAND_IN = r"""#!/bin/sh
n=${0##*/}
case $n in
  python3) case "${1##*/}" in archive-io.py) k=arc-$2;; calc-rates.py) k=rates;; *) exec /usr/bin/python3 "$@";; esac;;
  *) k=$n; echo "$n $*" >> "$ST/asked";;
esac
f=$ST/$k
[ "$n" = python3 ] && [ "$k" != rates ] && [ ! -f "$f" ] && exec /usr/bin/python3 "$@"
while [ -f "$f" ] && [ "$(/usr/bin/head -n1 "$f")" = hang ]; do /usr/bin/sleep 0.05; done
[ -f "$f" ] || { [ "$n" = python3 ] && [ "$k" != rates ] && exec /usr/bin/python3 "$@"; exit 1; }
/usr/bin/tail -n +2 "$f"
exit "$(/usr/bin/head -n1 "$f")"
"""
NAMES = "python3 wl-paste wl-copy qs zenity xdg-open gio curl wget hyprctl notify-send nyxus-open systemd-run systemctl pkexec sudo".split()

PROBE = r"""import Quickshell
import Quickshell.Io
import QtQuick
ShellRoot {
    id: root
    property var steps: STEPS
    property int at: -1
    property int waited: 0
    LazyLoader { id: ld; source: Qt.resolvedUrl("TARGET.qml") }
    function walk(it, out) {
        if (!it || it.visible === false || it.opacity === 0) return;
        if (it.text !== undefined && String(it.text) !== "") out.push(String(it.text).replace(/\n/g, " "));
        for (var i = 0; i < it.children.length; ++i) walk(it.children[i], out);
    }
    function shown() { var out = []; if (ld.item) walk(ld.item.contentItem, out); return out; }
    function run(js) { return new Function("app", "Bus", "look", js)(ld.item, Bus, look); }
    // what a person sees of the words: which are cut, and where they stand
    QtObject {
        id: look
        function every(it, out) {
            if (!it || it.visible === false || it.opacity === 0) return out;
            out.push(it);
            for (var i = 0; i < it.children.length; ++i) every(it.children[i], out);
            return out;
        }
        function all() { return every(ld.item.contentItem, []); }
        // the one shown piece of the window that has all of these properties
        function part(names) { return all().filter(function (x) { return names.every(function (n) { return x[n] !== undefined; }); })[0]; }
        function words() { return all().filter(function (x) { return x.text !== undefined && x.contentWidth !== undefined && x.truncated !== undefined && String(x.text).trim() !== ""; }); }
        function cut() { return words().filter(function (x) { return x.truncated; }).map(function (x) { return String(x.text); }); }
        function box(t) {
            var w = words(), exact = w.filter(function (x) { return String(x.text) === t; });
            var x = exact.length ? exact[0] : w.filter(function (y) { return String(y.text).indexOf(t) >= 0; })[0];
            if (!x) return null;
            var in_ = x.horizontalAlignment === Text.AlignRight ? x.width - x.contentWidth : x.horizontalAlignment === Text.AlignHCenter ? (x.width - x.contentWidth) / 2 : 0;
            var down = x.verticalAlignment === Text.AlignVCenter ? (x.height - x.contentHeight) / 2 : x.verticalAlignment === Text.AlignBottom ? x.height - x.contentHeight : 0;
            var p = x.mapToItem(ld.item.contentItem, in_, down);
            return { l: p.x, t: p.y, r: p.x + x.contentWidth, b: p.y + x.contentHeight };
        }
        // all of these stand whole within the window
        function inside(list) { return list.every(function (t) { var b = box(t); return !!b && b.l >= 0 && b.t >= 0 && b.r <= ld.item.contentItem.width && b.b <= ld.item.contentItem.height; }); }
        // the word `a` ends above the first key of the pad
        function above(a, key) { var x = box(a), k = box(key); if (!x || !k) return "not there"; return x.b <= k.t - 8; }
        // figures and units that run out of their own tile, into the next one
        function out() { return words().filter(function (x) {
            var p = x.parent; while (p && !(p.label !== undefined && p.meter !== undefined)) p = p.parent;
            return p && x.mapToItem(p, x.contentWidth, 0).x > p.width; }).map(function (x) { return String(x.text); }); }
        function tilted() { return all().filter(function (x) { return x.rotation !== undefined && Math.abs(x.rotation % 360) > 0.01; }).length; }
    }
    Process { id: put; onExited: root.act() }
    Process { id: grab; onExited: root.next() }
    Process { id: unhang; onExited: quitSoon.restart() }
    Timer { id: quitSoon; interval: 250; onTriggered: Qt.quit() }
    function finish() {
        unhang.command = ["/bin/sh", "-c", 'for f in "$ST"/*; do if [ -f "$f" ] && [ "$(/usr/bin/head -n1 "$f")" = hang ]; then echo 1 > "$f"; fi; done'];
        unhang.running = true;
    }
    function next() {
        at++;
        if (at >= steps.length) { root.finish(); return; }
        put.command = ["/bin/sh", Quickshell.env("ST") + "/steps/" + at]; put.running = true;
    }
    function act() {
        waited = 0;
        if (at === 0) { Bus.OPEN = true; ld.active = true; }
        try { if (steps[at].act) root.run(steps[at].act); } catch (e) { console.log("ACTFAIL " + steps[at].name + ": " + e); }
        poll.restart();
    }
    // a step is looked at once its own words are there and its fact holds (or after eight seconds, and then the test says
    // what is missing). A word that was on screen before the step would let it be read too early, so the fact counts too.
    function factOf(s) { try { return JSON.stringify(s.fact ? root.run("return " + s.fact) : null); } catch (e) { return "FACTFAIL " + e; } }
    Timer {
        id: poll; interval: 60; repeat: true
        onTriggered: {
            root.waited += 60;
            var s = root.steps[root.at], out = root.shown();
            var there = out.length > 1 && s.until.every(function (u) { return out.some(function (x) { return u.charAt(0) === "=" ? x.trim() === u.slice(1) : x.toLowerCase().indexOf(u.toLowerCase()) >= 0; }); });
            var fact = root.factOf(s);
            if (!(there && (!s.fact || fact === JSON.stringify(s.want)) && root.waited >= s.least) && root.waited < 8000) return;
            poll.stop();
            console.log("SHOWN\u001f" + s.name + "\u001f" + fact + "\u001f" + out.join("\u001f"));
            var dir = Quickshell.env("SHOTS");
            if (dir) { grab.command = ["/bin/sh", "-c", 'exec /usr/bin/grim "$1"', "sh", dir + "/" + s.name + ".png"]; grab.running = true; } else root.next();
        }
    }
    Timer { interval: 500; running: true; onTriggered: root.next() }
}
"""
BAD = []
sys.stdout.reconfigure(line_buffering=True)


def ok(cond, what, detail=""):
    print(("  ok   " if cond else "  FAIL ") + what + ("" if cond or not detail else "\n         " + str(detail)[:700]))
    if not cond:
        BAD.append(what)


def said(u, w):
    """A caption is drawn in capitals, so letters count and not their case; "=" asks for the whole text as it stands."""
    return w.strip() == u[1:] if u[0] == "=" else u.lower() in w.lower()


def real(tool):
    """The program itself, past the log-only stand-ins scripts/run-tests.sh puts first in PATH."""
    for d in os.environ.get("PATH", "/usr/bin").split(os.pathsep) + ["/usr/bin"]:
        p = os.path.join(d or ".", tool)
        try:
            if os.path.isfile(p) and os.access(p, os.X_OK) and b"TRIPWIRE" not in open(p, "rb").read(256):
                return p
        except OSError:
            pass
    return None


def step(name, act="", until=(), no=(), fact=None, want=None, files=None, sh="", least=0):
    """One state: answers for the stand-ins (key -> (exit code, text) | "hang" | None = it dies / the real one again) and a
    shell line `sh`, then the JS `act` (app = the window), then the words `until`; none of `no` may be there, and the JS
    expression `fact` must give `want`."""
    return dict(name=name, act=act, until=list(until), no=list(no), fact=fact, want=want, files=files or {}, sh=sh, least=least)


LOGS = {}


def start(key, target, steps, seed, size=None):
    """Lays out the tree, the stand-ins and the home of one window and lets it go through its steps; the log is judged in boot()."""
    tree, bin_, st, h, x = (RUN / (p + key) for p in ("t-", "b-", "s-", "h-", "x-"))
    shutil.copytree(QS, tree, ignore=shutil.ignore_patterns("__pycache__", "*.bak*", ".git", "tests"))
    for d in (bin_, st / "steps", h / ".config/nyxus", h / ".local/state/nyxus", h / "cache/nyxus", h / "Documents", x):
        d.mkdir(parents=True)
    x.chmod(0o700)
    for n in NAMES:
        (bin_ / n).write_text(STAND_IN); (bin_ / n).chmod(0o755)
    for i, s in enumerate(steps):
        sh = []
        for k, v in s["files"].items():
            f = st / "steps" / ("%d-%s" % (i, k))
            if v is None:
                sh.append('rm -f "%s"' % (st / k)); continue
            f.write_text(v if isinstance(v, str) else "%d\n%s" % v)
            sh.append('mv -f "%s" "%s"' % (f, st / k))
        (st / "steps" / str(i)).write_text("\n".join(sh + [s["sh"], "true"]) + "\n")
    (h / ".config/nyxus/settings.json").write_text('{"schema_version":5,"look_set":"ice"}')
    seed(h)
    (tree / "qs-probe-t0246.qml").write_text(PROBE.replace("TARGET", target).replace("OPEN", target[0].lower() + target[1:] + "Open")
        .replace("STEPS", json.dumps([{k: s[k] for k in ("name", "act", "until", "least", "fact", "want")} for s in steps])), encoding="utf-8")
    env = {"LANG": "C.UTF-8", "QML_XHR_ALLOW_FILE_READ": "1", "PATH": "%s:/usr/bin" % bin_, "ST": str(st), "HOME": str(h),
           "XDG_CACHE_HOME": str(h / "cache"), "XDG_RUNTIME_DIR": str(x), "TMPDIR": str(x), "PYTHONDONTWRITEBYTECODE": "1",
           "NYXUS_BIN_DIR": str(bin_), "SHOTS": SHOTS, "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/t0246-bus",
           "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent/t0246-bus", "WLR_BACKENDS": "headless", "WLR_LIBINPUT_NO_DEVICES": "1",
           "WLR_RENDERER": "pixman", "NYXUS_LOOK": "ice", "QT_QPA_PLATFORM": "wayland"}
    qs, cage, randr = real("qs") or real("quickshell"), real("cage"), real("wlr-randr")
    if not qs or not cage:
        LOGS[key] = "quickshell or cage is not installed"; return
    if size and not randr:
        LOGS[key] = None; return
    probe = [qs, "-p", str(tree / "qs-probe-t0246.qml")]
    if size:
        probe = ["/bin/sh", "-c", '"$1" --output HEADLESS-1 --custom-mode "$2" || exit 9; shift 2; exec "$@"', "sh", randr, size] + probe
    p = subprocess.run(["timeout", "-k", "5", "150", cage, "--"] + probe, env=env, capture_output=True, text=True)
    LOGS[key] = p.stdout + p.stderr


def together(windows):
    """Three at a time, while this test has the lane."""
    lockp = pathlib.Path(os.environ.get("NYX_HEAVY_LOCK", str(pathlib.Path.home() / ".nyx-test" / "heavy.lock")))
    lockp.parent.mkdir(parents=True, exist_ok=True)
    with open(lockp, "w") as lk, ThreadPoolExecutor(3) as pool:
        fcntl.flock(lk, fcntl.LOCK_EX)
        for f in [pool.submit(start, *w) for w in windows if not ONLY or w[0] in ONLY]:
            f.result()


def boot(key, steps):
    if key not in LOGS:
        return None
    print(key)
    if LOGS[key] is None:
        print("  SKIPPED, not passed: a window of its own size needs wlr-randr, which is not installed here"); return None
    st, h = RUN / ("s-" + key), RUN / ("h-" + key)
    log = re.sub(r"\x1b\[[0-9;]*m", "", LOGS[key])
    got = {}
    for line in log.splitlines():
        if "SHOWN" + SEP in line:
            f = line.split("SHOWN" + SEP, 1)[1].split(SEP)
            got[f[0]] = (f[1], f[2:])
    if not got:
        ok(False, "%s: the window was drawn" % key, log[-1500:]); return None
    ok("ACTFAIL" not in log, "%s: every step could be done" % key, "\n".join(l for l in log.splitlines() if "ACTFAIL" in l))
    for s in steps:
        if s["name"] not in got:
            ok(False, s["name"] + ": reached", log[-600:]); continue
        fact, words = got[s["name"]]
        for u in s["until"]:
            ok(any(said(u, w) for w in words), "%s: says “%s”" % (s["name"], u.lstrip("=")), " | ".join(words))
        for u in s["no"]:
            hit = [w for w in words if said(u, w)]
            ok(not hit, "%s: does not say “%s”" % (s["name"], u.lstrip("=")), hit)
        if s["fact"]:
            ok(fact == json.dumps(s["want"], separators=(",", ":"), ensure_ascii=False), "%s: %s is %s" % (s["name"], s["fact"][:70], json.dumps(s["want"])), fact)
    return h, st


J = lambda **k: (0, json.dumps(k) + "\n")
STATE = ".local/state/nyxus/calculator.json"
UNREAD = "The saved history could not be read."
RATES = {"base": "EUR", "asOf": "2026-12-22", "rates": {"USD": 1.1, "GBP": 0.85, "JPY": 160.0}, "source": "European Central Bank"}
PASTE = lambda t, rc=0: {"wl-paste": (rc, t)}
CASH = 'app.setMode("convert"); app.cvCatId = "currency";'

NEW = [
    step("n01 a first run is not a failure", 'app.setMode("standard");', no=[UNREAD], fact="app.stateFailed === true", want=False, least=300),
    step("n02 a sum is kept", 'app.press("C"); app.press("2"); app.press("+"); app.press("2"); app.press("=");', fact="app.tape.length", want=1, least=900),
    step("n03 an empty clipboard says so", "app.pasteNumber();", ["The clipboard is empty."], files=PASTE("", 1)),
    step("n04 blank text says so", "app.pasteNumber();", ["There are no numbers on the clipboard."], files=PASTE("  \n")),
    step("n05 words say so", "app.pasteNumber();", ["The clipboard does not hold a number or a sum."], files=PASTE("hello there")),
    step("n06 a number is taken", 'app.press("C"); app.pasteNumber();', no=["does not hold a number"], fact="app.expr", want="1234.5", files=PASTE("1,234.5"), least=700),
    step("n07 no rates yet", CASH, ["Getting today's exchange rates"], ["=Never"], files={"rates": "hang"}),
    step("n08 the helper's own sentence, and no invented zero", "", ["The bank did not answer.", "Could not get exchange rates"], ["Offline: showing", "=Never", "=0"], files={"rates": J(ok=False, error="The bank did not answer.")}),
    step("n09 a helper that dies in the middle", "app.fetchRates(true);", ["Could not get the rates."], ["Getting today's"], files={"rates": (0, "")}),
    step("n10 good rates", "app.fetchRates(true);", ["European Central Bank", "22 Dec"], ["Could not get", "The bank did not"], files={"rates": J(ok=True)}, sh="cp $HOME/rates.json $HOME/cache/nyxus/rates.json"),
    step("n11 a failed update keeps them and says why", "app.fetchRates(true);", ["The bank did not answer.", "Showing rates from 22 Dec"], ["Offline"], fact="!!app.ratesFeed", want=True, files={"rates": J(ok=False, error="The bank did not answer.")}),
    step("n12 a spoiled rates file does not take them away", "", [], ["No exchange rates yet"], fact="!!app.ratesFeed", want=True, sh="echo '{\"base' > $HOME/cache/nyxus/rates.json", least=1200),
    step("n13 Date mode is a mode to come back to", 'app.setMode("date");', least=1100),
]
BROKEN = [
    step("b01 a spoiled history is said", "", [UNREAD], fact="app.tape.length", want=0),
    step("b02 a mode change does not write over it", 'app.setMode("scientific");', least=1500),
    step("b03 and it is still there", "", sh="cp $HOME/%s $ST/kept" % STATE),
    step("b04 a stored value is saved, and the spoiled file is put aside for it", 'app.setMode("standard"); app.press("5"); app.mem("M+");', ["was kept as a file of its own"], fact="app.memList.length", want=1, least=1500),
    step("b05 the panel still says what it could not read", 'app.togglePanel("history");', [UNREAD, "=\u2014"], ["No calculations yet"], fact="app.tape.length", want=0, sh="cp $HOME/%s $ST/stored" % STATE, least=600),
    step("b06 until there is a new sum", 'app.togglePanel("history"); app.press("C"); app.press("3"); app.press("+"); app.press("4"); app.press("="); app.togglePanel("history");', ["=1"], [UNREAD], fact="app.tape.length", want=1, least=1500),
]
STUCK = [
    step("k01 a history that cannot be read, in a folder that cannot be changed", "", [UNREAD], fact="app.tape.length", want=0),
    step("k02 says that nothing is saved", 'app.press("5"); app.mem("M+");', ["Nothing is saved"], fact="app.memList.length", want=1, least=900, sh="chmod 555 $HOME/.local/state/nyxus"),
    step("k03 and leaves it alone", "", sh="chmod 755 $HOME/.local/state/nyxus; cp $HOME/%s $ST/kept" % STATE),
]
# the small windows: every word whole, every line in its place
SUM = "The clipboard does not hold a number or a sum."
OLD_RATES = "Showing rates from 22 Dec"


def small(k):
    keep = "[look.cut(), look.inside(%s)]" % json.dumps(["HISTORY", "COPY"])
    return [
        step(k + "1 an unread history is still said after four seconds", "", [UNREAD], fact=keep, want=[[], True], least=4000),
        step(k + "2 and in the History panel, where no 0 stands for it", 'app.togglePanel("history");', [UNREAD, "=\u2014"], ["No calculations yet", "=0 "], fact=keep, want=[[], True], least=700),
        step(k + "3 a sentence stands whole, and pushes nothing away", 'app.togglePanel("history"); app.memList = [5, 12.5]; app.pasteNumber();', [SUM], fact=keep, want=[[], True], files=PASTE("hello there")),
        step(k + "4 and it stays long enough to be read", "", [SUM], fact=keep, want=[[], True], least=1500),
        step(k + "5 the two dates", 'app.setMode("date");', [], fact="[look.cut(), look.out()]", want=[[], []], least=700),
        step(k + "6 a date plus a month", 'var d = look.part(["sub", "statRows", "ay"]); d.sub = "add"; d.fy = 2024; d.fm = 1; d.fd = 31; d.am = 1;', ["=Q1"], fact="[look.cut(), look.out()]", want=[[], []], least=500),
        step(k + "7 a failed update: both lines above the keys", CASH, ["The bank did not answer.", OLD_RATES], fact='look.above("%s", "7")' % OLD_RATES, want=True,
             files={"rates": J(ok=False, error="The bank did not answer.")}, sh="cp $HOME/rates.json $HOME/cache/nyxus/rates.json", least=700),
    ]


DATE = [step("d01 opens where it was left", "", fact="[app.mode, app.tape.length]", want=["date", 1], least=900)]

D = "$HOME/Documents"
AT = lambda n: 'app.openPath("@H/Documents/%s");' % n
HERE = lambda n: 'app.ipcDoor.extract("@H/Documents/%s", "here");' % n
STANDS = "[app.stack.length, app.canEdit, String(app.arch.name), app.loading]"
SUMS = "find $HOME/cache/nyxus/archive -name '*.zip' -exec sha256sum {} + | sort > $ST/%s"
ARCHIVE = [
    step("a01 a dead helper is not an empty list", "", ["The recent list could not be read."], ["Archives you open show up here."], files={"arc-recent": (1, ""), "arc-places": (1, "")}),
    step("a02 the floor of the window is used", AT("small.zip"), ["What's inside", "Largest", "a line of the first file", "=notes.txt", "Pictures"], fact="app.dockEntry.p", want="notes.txt", files={"arc-recent": None}),
    step("a03 a long list keeps the floor", AT("many.zip"), ["=file-001.txt"], ["What's inside"], fact="app.rows.length", want=60),
    step("a04 this one does not open", HERE("spoiled.zip"), ["not an archive"], fact="[app.opening === null, app.loading]", want=[True, False]),
    step("a05 so the next one is not unpacked for it", AT("small.zip"), ["=notes.txt"], fact="app.busy", want="", least=1500),
    step("a06 a locked one, left locked", HERE("locked.zip"), ["Unlock"], fact="app.sheet", want="pw"),
    step("a07 leaves nothing behind either", 'app.sheet = ""; ' + AT("small.zip"), ["=notes.txt"], fact="app.busy", want="", least=1500),
    step("a08 an inner archive that is spoiled", AT("outer.zip"), ["=inner.zip"], fact="[app.stack.length, app.canEdit]", want=[0, True]),
    step("a09 changes nothing", 'app.openInner({ p: "inner-spoiled.zip" });', ["not an archive"], fact="[app.stack.length, app.canEdit, String(app.arch.name)]", want=[0, True, "outer.zip"]),
    step("a10 a good inner one", 'app.openInner({ p: "inner.zip" });', ["=deep.txt"], fact="[app.stack.length, app.canEdit]", want=[1, False]),
    step("a11 the way back is gone", "app.leaveInner();", ["not there"], fact="[app.stack.length, app.canEdit, String(app.arch.name)]", want=[1, False, "inner.zip"], sh="mv %s/outer.zip %s/away.zip" % (D, D)),
    step("a12 the way back works again", "app.leaveInner();", ["=inner.zip"], fact="[app.stack.length, app.canEdit, String(app.arch.name)]", want=[0, True, "outer.zip"], sh="mv %s/away.zip %s/outer.zip" % (D, D)),
]
INNER = [
    step("a12a0 an archive with others in it", AT("outer.zip"), ["=inner.zip"], fact=STANDS, want=[0, True, "outer.zip", False]),
    step("a12a back, pressed twice at once", 'app.openInner({ p: "inner.zip" });', ["=deep.txt"], fact="app.stack.length", want=1),
    step("a12b leaves the outer one standing for itself", "app.leaveInner(); app.leaveInner();", ["=inner.zip"], fact=STANDS, want=[0, True, "outer.zip", False], least=900),
    step("a12b2 and with a slow helper: in", 'app.openInner({ p: "inner.zip" });', ["=deep.txt"], fact=STANDS, want=[1, False, "inner.zip", False]),
    step("a12b3 back", "app.leaveInner();", fact="app.loading", want=True, files={"arc-list": "hang"}, least=400),
    step("a12b4 and back again before the first one answered", "app.leaveInner();", fact="app.loading", want=True, least=400),
    step("a12b5 the outer one stands for itself", "", ["=inner.zip"], fact=STANDS, want=[0, True, "outer.zip", False], files={"arc-list": None}, least=500),
    step("a12c two archives deep", AT("box.zip"), ["=outer.zip"], fact=STANDS, want=[0, True, "box.zip", False]),
    step("a12d and deeper", 'app.openInner({ p: "outer.zip" });', ["=inner.zip"], fact=STANDS, want=[1, False, "outer.zip", False]),
    step("a12e and deeper still", 'app.openInner({ p: "inner.zip" });', ["=deep.txt"], fact=STANDS, want=[2, False, "inner.zip", False]),
    step("a12f back twice is two steps", "app.leaveInner(); app.leaveInner();", ["=outer.zip"], fact=STANDS, want=[0, True, "box.zip", False], least=900),
    step("a12g an inner one again", 'app.openInner({ p: "outer.zip" });', ["=inner.zip"], fact=STANDS, want=[1, False, "outer.zip", False]),
    step("a12h a spoiled one leaves it a copy that cannot be changed", AT("spoiled.zip"), ["not an archive"], fact=STANDS, want=[1, False, "outer.zip", False], sh=SUMS % "before"),
    step("a12i so does a locked one", AT("sealed.7z"), ["Unlock"], fact="app.sheet", want="pw"),
    step("a12j left locked", 'look.part(["passwordBox", "wrong"]).cancelled();', ["Left locked."], fact=STANDS, want=[1, False, "outer.zip", False]),
    step("a12k nothing is added to a copy", 'app.addFiles(["@H/Documents/small.zip"], "ask");', [], ["Added"], fact=STANDS, want=[1, False, "outer.zip", False], least=1500),
    step("a12l another archive is still opening", AT("many.zip"), [], fact="app.loading", want=True, files={"arc-list": "hang"}, sh=SUMS % "after"),
    step("a12m extract here is asked for in the middle of it", HERE("here/parcel.zip"), [], fact="app.loading", want=True, least=700),
    step("a12m2 and is done all the same", "", ["Unpacked into"], fact="[String(app.arch.name), app.busy]", want=["parcel.zip", ""], files={"arc-list": None}, least=900),
    step("a12n a reload does not call off an archive that is opening", AT("many.zip") + " app.reload();", ["=file-001.txt"], fact=STANDS, want=[0, True, "many.zip", False], least=700),
    step("a12o a file is being read", AT("box.zip"), ["=outer.zip", "Looking inside"], ["could not be read"], fact=STANDS, want=[0, True, "box.zip", False], files={"arc-peek": "hang"}, least=900),
    step("a12p and shown", "", ["An archive inside this archive"], files={"arc-peek": J(ok=True, kind="archive", label="ZIP", name="outer.zip")}, least=700),
    step("a12q it is read again", "app.peek = ({}); app.refreshPreview();", ["Looking inside"], fact="look.tilted()", want=1, files={"arc-peek": "hang"}, least=1000),
    step("a12r and its picture stands straight afterwards", "", ["An archive inside this archive"], fact="look.tilted()", want=0, files={"arc-peek": J(ok=True, kind="archive", label="ZIP", name="outer.zip")}, least=700),
]
ARCHIVE += [
    step("a12s with nothing chosen, the first file that can be shown", AT("mixed.zip"), ["readable words"], ["No preview"], fact="app.dockEntry.p", want="notes.md"),
    step("a12t also when it lies deeper", AT("deeper.zip"), ["words further in"], ["No preview"], fact="app.dockEntry.p", want="Texts/one.txt"),
    step("a12u a folder is called a folder", "for (var i = 0; i < app.rows.length; i++) if (app.rows[i].d) app.cur = i;", ["This folder"], ["This file"], fact="!!app.dockEntry.d", want=True),
    step("a12v and a file a file", "for (var i = 0; i < app.rows.length; i++) if (!app.rows[i].d) app.cur = i;", ["This file"], ["This folder"], fact="!!app.dockEntry.d", want=False),
    step("a13 no file chooser", 'app.runPick("exdest", ["pickdir", "/"]);', ["The file picker is not installed."], files={"arc-peek": None, "arc-pickdir": J(ok=False, path="", error="The file picker is not installed.")}),
    step("a14 a chooser that dies", 'app.say("", false, ""); app.runPick("exdest", ["pickdir", "/"]);', ["The file picker could not be opened."], files={"arc-pickdir": (1, "")}),
    step("a15 a cancel is not a failure", 'app.say("", false, ""); app.runPick("exdest", ["pickdir", "/"]);', [], ["file picker"], files={"arc-pickdir": J(ok=False, path="", cancelled=True)}, least=900),
    step("a16 no made-up sizes", 'app.openMake(["@H/Documents/small.zip"], "");', ["The size could not be measured."], ["0 files"], files={"arc-stat": (1, "")}),
    step("a17 the real ones", "app.statSources();", ["1 files"], ["could not be measured"], files={"arc-stat": None}),
    step("a18 the usual places", 'app.sheet = ""; app.openExtract();', ["The usual places could not be read."], []),
]


def archives(h):
    d = h / "Documents"
    pix = bytes.fromhex("89504e470d0a1a0a0000000d4948445200000001000000010802000000907753de0000000c49444154789c63606060000000040001f61738550000000049454e44ae426082")
    def pack(name, members):
        with zipfile.ZipFile(d / name, "w") as z:
            for n, b in members:
                z.writestr(n, b)
    pack("small.zip", [("notes.txt", "a line of the first file\n" * 3), ("photo.png", pix), ("Letters/one.txt", "x" * 9000)])
    pack("many.zip", [("file-%03d.txt" % i, "x") for i in range(1, 61)])
    pack("inner.zip", [("deep.txt", "deep")])
    (d / "spoiled.zip").write_bytes(b"PK\x03\x04" + b"\x00nonsense" * 40)
    pack("outer.zip", [("inner.zip", (d / "inner.zip").read_bytes()), ("inner-spoiled.zip", (d / "spoiled.zip").read_bytes())])
    pack("mixed.zip", [("a-first.bin", bytes(range(256)) * 8), ("b.so", bytes(300)), ("notes.md", "readable words")])
    pack("deeper.zip", [("a-first.bin", bytes(range(256)) * 8), ("Texts/one.txt", "words further in")])
    pack("box.zip", [("outer.zip", (d / "outer.zip").read_bytes())])
    (d / "here").mkdir()
    shutil.copy(d / "small.zip", d / "here/parcel.zip")
    subprocess.run([real("7z"), "a", "-tzip", "-psecret", "-bso0", "-bsp0", str(d / "locked.zip"), str(d / "small.zip")], check=True)
    subprocess.run([real("7z"), "a", "-t7z", "-psecret", "-mhe=on", "-bso0", "-bsp0", str(d / "sealed.7z"), str(d / "small.zip")], check=True)       # not even its names can be read


def put_state(text):
    def seed(h):
        (h / STATE).write_text(text)
    return seed


try:
    torn = '{"v":1,"mode":"standard","tape":[{"expr":"7+7","result":"14"},{"exp'
    def unread(h):
        (h / STATE).write_text(torn)
        (h / "rates.json").write_text(json.dumps(RATES))
    SMALL = [(k, small(k + "-"), size) for k, size in (("small", "400x720"), ("smallest", "380x640"))]
    for key, part in (("archive", ARCHIVE), ("inner", INNER)):
        for s in part:
            s["act"] = s["act"].replace("@H", str(RUN / ("h-" + key)))
    together([("inner", "Archive", INNER, archives), ("archive", "Archive", ARCHIVE, archives), ("new", "Calculator", NEW, lambda h: (h / "rates.json").write_text(json.dumps(RATES))),
              ("broken", "Calculator", BROKEN, put_state(torn)), ("stuck", "Calculator", STUCK, put_state(torn))] + [(k, "Calculator", steps, unread, size) for k, steps, size in SMALL])
    kept = None
    got = boot("new", NEW)
    if got:
        kept = (got[0] / STATE).read_text() if (got[0] / STATE).exists() else ""
        doc = json.loads(kept) if kept else {}
        ok(len(doc.get("tape", [])) == 1 and doc.get("mode") == "date", "what is on the disk: one sum, and Date as the last mode", kept)
        ok("graph" in doc and "graph" not in (doc.get("tape") or [{}])[0], "what is on the disk: the graphs, in their own place", kept)
    got = boot("broken", BROKEN)
    if got:
        ok((got[1] / "kept").read_text() == torn, "the spoiled history lies there byte for byte after a mode change", (got[1] / "kept").read_text()[:300])
        try: n = len(json.loads((got[0] / STATE).read_text())["tape"])
        except ValueError: n = -1
        ok(n == 1, "and after a new sum the file is whole again", n)
        aside = sorted((got[0] / STATE).parent.glob("calculator-unread-*.json"))
        ok(len(aside) == 1 and aside[0].read_text() == torn, "the spoiled history lies beside it, byte for byte", [str(a) for a in aside])
        ok('"mem":[5]' in ((got[1] / "stored").read_text() if (got[1] / "stored").exists() else ""), "the stored value is in the file at once")
    got = boot("stuck", STUCK)
    if got:
        ok((got[1] / "kept").read_text() == torn, "where it cannot be put aside, it is not written over", (got[1] / "kept").read_text()[:300])
    for k, steps, _ in SMALL:
        boot(k, steps)
    together([("date", "Calculator", DATE, put_state(kept or '{"v":1,"mode":"date","tape":[{"expr":"2+2","result":"4","raw":"4","at":1}]}'))])
    boot("date", DATE)
    HAD = ["box.zip", "deeper.zip", "here", "inner.zip", "locked.zip", "many.zip", "mixed.zip", "outer.zip", "sealed.7z", "small.zip", "spoiled.zip"]
    for key, part in (("archive", ARCHIVE), ("inner", INNER)):
        got = boot(key, part)
        if got:
            left = sorted(p.name for p in (got[0] / "Documents").iterdir())
            ok(left == HAD, "%s: nothing was unpacked that nobody asked for" % key, left)
        if got and key == "inner":
            here = sorted(str(p.relative_to(got[0] / "Documents/here")) for p in (got[0] / "Documents/here").rglob("*") if p.is_file())
            ok(here == ["parcel.zip", "parcel/Letters/one.txt", "parcel/notes.txt", "parcel/photo.png"], "what was asked for while another archive was opening lies on the disk", here)
            before, after = ((got[1] / n).read_text() if (got[1] / n).exists() else "" for n in ("before", "after"))
            ok(before and before == after, "the copies in the cache are byte for byte what they were", before + after)
    # the helper itself: no chooser at all is an error, a cancel is not
    if not ONLY:
        print("helper")
        ch = RUN / "home/.cache/nyxus/archive/x"; ch.mkdir(parents=True)
        with zipfile.ZipFile(ch / "copy.zip", "w") as z: z.writestr("one.txt", "one")
        with zipfile.ZipFile(RUN / "own.zip", "w") as z: z.writestr("one.txt", "one")
        (RUN / "two.txt").write_text("two")
        for where, may in ((ch / "copy.zip", False), (RUN / "own.zip", True)):
            env = {"PATH": "/usr/bin", "HOME": str(RUN / "home"), "LANG": "C.UTF-8"}
            say = lambda *a: json.loads(subprocess.run([sys.executable, "-I", "-B", str(QS / "archive-io.py"), *a], capture_output=True, text=True, env=env).stdout.strip().splitlines()[-1])
            old = where.read_bytes()
            ok(say("list", str(where)).get("editable") is may, "%s: may be changed: %s" % (where.name, may))
            r = say("add", str(where), "--", str(RUN / "two.txt"))
            ok(r.get("ok") is may and (where.read_bytes() != old) is may, "%s: something added to it: %s" % (where.name, may), r)
        none, cancel = RUN / "none", RUN / "cancel"
        none.mkdir(); cancel.mkdir(); (cancel / "zenity").write_text("#!/bin/sh\nexit 1\n"); (cancel / "zenity").chmod(0o755)
        for op in ("pickdir", "pickfiles", "pick"):
            for d, words, what in ((none, "is not installed", "no chooser is an error"), (cancel, "", "a cancel is a cancel")):
                p = subprocess.run([sys.executable, "-I", "-B", str(QS / "archive-io.py"), op, str(RUN)], capture_output=True, text=True,
                                   env={"PATH": str(d), "HOME": str(RUN / "home"), "LANG": "C.UTF-8"})
                try: a = json.loads(p.stdout.strip().splitlines()[-1])
                except (ValueError, IndexError): a = {}
                ok(a.get("ok") is False and ((words in a.get("error", "") and not a.get("cancelled")) if words else a.get("cancelled") is True), "%s: %s" % (op, what), p.stdout[-300:] + p.stderr[-300:])
    print("test_t0246_calc_archive_shown: " + ("PASS" if not BAD else "FAIL %d" % len(BAD)))
finally:
    shutil.rmtree(RUN, ignore_errors=True)
sys.exit(1 if BAD else 0)
