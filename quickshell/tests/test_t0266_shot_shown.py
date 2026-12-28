#!/usr/bin/env python3
"""T-0266, Screenshot: the real window, opened in a headless cage and judged by what is SHOWN.

The window still asks for 560x480. The Capture page leads with the desk: every window on show and the last region stand in
the drawing where they stand on the desk, and the part that lights up is the one the chosen capture takes. Before the list
of captures has been read no figure stands for it (a dash, never a nought); once it has, the figures are the folder's own.
In the small window and in a wide one no word is cut, the wide pages run to the window's foot, and every control the
window had is still there. Annotate shows the picture's size and its marks beside it, and a mark can be chosen and taken
away there.

The captures are made here, in a temporary home; the helper is the real one; nothing is captured, copied or opened.

    python3 -I -B tests/test_t0266_shot_shown.py TREE [wide|small]        T0266_SHOTS=dir keeps pictures
"""
import fcntl, json, os, pathlib, re, shutil, struct, subprocess, sys, tempfile, time, zlib
from concurrent.futures import ThreadPoolExecutor

QS = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else pathlib.Path(__file__).resolve().parents[1]).resolve()
ONLY = sys.argv[2:]
SHOTS = os.environ.get("T0266_SHOTS", "")
BASE = pathlib.Path(os.environ.get("NYX_TEST_TMP", pathlib.Path.home() / ".nyx-test" / "tmp"))
BASE.mkdir(parents=True, exist_ok=True)
RUN = pathlib.Path(tempfile.mkdtemp(prefix="t0266-", dir=BASE))
sys.stdout.reconfigure(line_buffering=True)
BAD, LOGS = [], {}

STAND_IN = r"""#!/bin/sh
[ "${0##*/}" = python3 ] || exit 1
while [ -f "$ST/hold" ]; do /usr/bin/sleep 0.05; done
exec /usr/bin/python3 "$@"
"""
NAMES = "python3 wl-paste wl-copy qs hyprctl grim slurp hyprpicker notify-send gio xdg-open systemctl pkexec sudo curl".split()

PROBE = r"""import Quickshell
import Quickshell.Io
import QtQuick
ShellRoot {
    id: root
    property var steps: STEPS
    property int at: -1
    property int waited: 0
    LazyLoader { id: ld; source: Qt.resolvedUrl("Screenshot.qml") }
    function win() { var a = ld.item; return a.editorWindow && a.editorWindow.visible ? a.editorWindow : a.hubWindow; }
    function run(js) { return new Function("app", "hub", "Bus", "WinCtl", "look", js)(ld.item, ld.item ? ld.item.hubWindow : null, Bus, WinCtl, look); }
    QtObject {
        id: look
        function every(it, out) {
            if (!it || it.visible === false || it.opacity === 0) return out;
            out.push(it);
            for (var i = 0; i < it.children.length; ++i) every(it.children[i], out);
            return out;
        }
        function all() { return every(root.win().contentItem, []); }
        function part(names) { return all().filter(function (x) { return names.every(function (n) { return x[n] !== undefined; }); })[0]; }
        function words() { return all().filter(function (x) { return x.text !== undefined && x.contentWidth !== undefined && x.truncated !== undefined && String(x.text).trim() !== ""; }); }
        function cut() { return words().filter(function (x) { return x.truncated && (x.implicitWidth > x.width + 0.5 || x.lineCount > 1); }).map(function (x) { return String(x.text); }); }
        // how far the lowest card ends above the window's own foot
        function foot() {
            var c = root.win().contentItem, low = 0;
            all().forEach(function (x) { if (x.inset !== undefined && x.lead !== undefined && x.capH !== undefined && x.width > 60) low = Math.max(low, x.mapToItem(c, 0, x.height).y); });
            return Math.round(c.height - low);
        }
        function desk() { return part(["pick", "region", "screens", "reg"]); }
        // is there a piece of the drawing where this piece of the desk is? (within two pixels)
        function drawn(x, y, w, h) {
            var d = desk(), s = d.box, k = d.k;
            return every(d, []).some(function (i) {
                if (i === d) return false;
                var p = i.mapToItem(d, 0, 0);
                return Math.abs(p.x - (d.ox + (x - s.x) * k)) <= 2 && Math.abs(p.y - (d.oy + (y - s.y) * k)) <= 2 && Math.abs(i.width - w * k) <= 2 && Math.abs(i.height - h * k) <= 2;
            });
        }
        // the shapes of the drawing with a bright line or fill
        function bright() { var d = desk(); return every(d, []).filter(function (i) { return i.color !== undefined && i.color.a > 0.8 || i.border !== undefined && i.border.width > 0 && i.border.color.a > 0.8; }).length; }
        // the button that carries this name for a screen reader, pressed
        function press(name) { var x = all().filter(function (i) { return i.Accessible !== undefined && String(i.Accessible.name) === name; })[0]; if (!x) return false; x.Accessible.pressAction(); return true; }
    }
    Process { id: put; onExited: root.act() }
    Process { id: grab; onExited: root.next() }
    function next() {
        at++;
        if (at >= steps.length) { Qt.quit(); return; }
        put.command = ["/bin/sh", "-c", steps[at].sh || "true"]; put.running = true;
    }
    function act() {
        waited = 0;
        if (at === 0) { Bus.screenshotOpen = true; ld.active = true; }
        poll.acted = false; poll.restart();
    }
    function factOf(s) { try { return JSON.stringify(s.fact ? root.run("return " + s.fact) : null); } catch (e) { return "FACTFAIL " + e; } }
    Timer {
        id: poll; interval: 80; repeat: true
        property bool acted: false
        onTriggered: {
            root.waited += 80;
            var s = root.steps[root.at];
            if (!poll.acted) { if (!ld.item) return; poll.acted = true; try { if (s.act) root.run(s.act); } catch (e) { console.log("ACTFAIL " + s.name + ": " + e); } return; }
            var out = look.words().map(function (x) { return String(x.text).replace(/\n/g, " "); });
            var there = out.length > 1 && s.until.every(function (u) { return out.some(function (x) { return u.charAt(0) === "=" ? x.trim() === u.slice(1) : x.toLowerCase().indexOf(u.toLowerCase()) >= 0; }); });
            var fact = root.factOf(s);
            if (!(there && (!s.fact || fact === JSON.stringify(s.want)) && root.waited >= 500) && root.waited < 7000) return;
            poll.stop();
            console.log("SHOWN\u001f" + s.name + "\u001f" + fact + "\u001f" + out.join("\u001f"));
            var dir = Quickshell.env("SHOTS");
            if (dir) { grab.command = ["/bin/sh", "-c", 'exec /usr/bin/grim "$1"', "sh", dir + "/" + s.name + ".png"]; grab.running = true; } else root.next();
        }
    }
    Timer { interval: 400; running: true; onTriggered: root.next() }
}
"""


def ok(cond, what, detail=""):
    print(("  ok   " if cond else "  FAIL ") + what + ("" if cond or not detail else "\n         " + str(detail)[:700]))
    if not cond:
        BAD.append(what)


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


def png(path, w, h, grey, age):
    row = b"\0" + bytes([grey]) * w
    def chunk(t, d): return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d))
    path.write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 0, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(row * h)) + chunk(b"IEND", b""))
    os.utime(path, (time.time() - age,) * 2)


def step(name, act="", until=(), no=(), fact=None, want=None, sh=""):
    return dict(name=name, act=act, until=list(until), no=list(no), fact=fact, want=want, sh=sh)


DESK = ('WinCtl.mons=[{id:0,name:"A",x:0,y:0,w:1920,h:1200,wsId:1,special:""}];'
        'WinCtl.wins=[{address:"a",mon:0,wsId:1,vis:true,x:60,y:60,w:1000,h:860},{address:"b",mon:0,wsId:1,vis:true,x:900,y:200,w:940,h:760},'
        '{address:"c",mon:0,wsId:2,vis:true,x:10,y:900,w:300,h:200}];WinCtl.activeAddr="b";app._pick="region";')
FIGURES = 'look.words().filter(function(x){return /^(–|\\d+)$/.test(String(x.text)) && x.font.pixelSize>=26;}).map(function(x){return String(x.text);}).slice(0,2)'
CARDS = ["=Region", "=Window", "=Full Screen", "=Delay Timer", "=Last region", "=Copy text", "=Scrolling", "=Colour", "=Off", "=3", "=5", "=10", "=Annotate", "Ready to capture"]


def pages(k):
    wide = k == "wide"
    out = [
        step(k + "-unread", DESK, ["Ready to capture"], ["0 shots", "0 B"], FIGURES, ["–", "–"], sh='true'),
        step(k + "-read", "", ["6 shots"], [], "[hub.libToday, hub.libCount]", [3, 6], sh='rm -f "$ST/hold"'),
        step(k + "-desk", "", [], [], "[look.drawn(60,60,1000,860), look.drawn(900,200,940,760), look.drawn(10,900,300,200), look.drawn(300,200,1240,760), look.drawn(0,0,1920,1200)]", [True, True, False, True, True]),
        step(k + "-moved", 'var w=WinCtl.wins.slice(); w[0]=Object.assign({},w[0],{x:500,y:120,w:700,h:500}); WinCtl.wins=w;', [], [], "[look.drawn(500,120,700,500), look.drawn(60,60,1000,860)]", [True, False]),
        step(k + "-over", 'look.desk().region="300,200 3000x2000"; var w=WinCtl.wins.slice(); w[0]=Object.assign({},w[0],{x:-400,y:120,w:700,h:500}); WinCtl.wins=w;', [], [],
             "[look.drawn(300,200,1620,1000), look.drawn(300,200,3000,2000), look.drawn(0,120,300,500), look.drawn(-400,120,700,500)]", [True, False, True, False]),
        step(k + "-gone", 'look.desk().region="5000,200 300x200";', [], [], "look.desk().reg===null", True),
        step(k + "-pick", "app.movePick(1);", [], [], "[look.desk().pick, look.bright()>0]", ["window", True]),
        step(k + "-controls", "app.movePick(-1);", CARDS + ["=Region", "=Stop" if not wide else "=Record", "=Save and copy" if not wide else "Copy it"], [], "look.cut()", []),
        step(k + "-recents", "hub.scope='all'; hub.page='recents';", ["=Folder", "=Today", "=All", "=Annotate", "=Copy", "=Pin", "=Share"], [], "look.cut().filter(function(t){return !/\\.png$/.test(t);})", []),
        step(k + "-options", "hub.page='options';", ["Save to", "File name", "Quick-share folder", "=PNG", "=JPG", "Next: nyxus-", "Copy to the clipboard", "Open the editor afterwards", "Include the pointer", "Shutter sound"], [], "look.cut()", []),
    ]
    if wide:
        # the small screen has no room for it with its margins: there the shared window fits itself (AppWindow.fitToScreen)
        out[2:2] = [step("wide-size", "", [], [], "[hub.implicitWidth, hub.implicitHeight]", [560, 480])]
        out[8:8] = [step("wide-foot", "app.movePick(-1);", [], [], "look.foot()>=14 && look.foot()<=18", True)]
        out += [step("wide-options-foot", "", [], [], "look.foot()>=14 && look.foot()<=18", True),
                step("wide-recents-foot", "hub.page='recents';", ["1240 × 760"], [], "look.foot()>=14 && look.foot()<=18", True),
                step("edit", "app.annotate(hub.shots[0].path);", ["1240 × 760", "=Highlighter", "=Pixelate"], [], "look.cut().filter(function(t){return !/\\.png/.test(t);})", []),
                step("edit-marks", 'var e=app.editorWindow; e.addItem({type:"arrow",x1:300,y1:500,x2:120,y2:330,color:"#ff4d2e",w:8}); e.addItem({type:"step",x:620,y:225,n:1,color:"#ff4d2e",w:8}); e.sel=-1; e.rev++;', ["=Arrow", "=Step 1"], [], "app.editorWindow.items.length", 2),
                step("edit-choose", 'look.press("Arrow");', ["=Arrow"], [], "app.editorWindow.sel", 0),
                step("edit-delete", 'look.press("Delete Arrow");', ["=Step 1"], ["=Arrow"], "app.editorWindow.items.map(function(i){return i.type;})", ["step"])]
    return out


def start(key, steps, size):
    tree, b, st, h, x = (RUN / (p + key) for p in ("t-", "b-", "s-", "h-", "x-"))
    shutil.copytree(QS, tree, ignore=shutil.ignore_patterns("__pycache__", "*.bak*", ".git", "tests"))
    lib = h / "Pictures/Screenshots"
    for d in (b, st, lib, h / ".config/nyxus", h / ".local/state/nyxus", x):
        d.mkdir(parents=True)
    x.chmod(0o700)
    (st / "hold").write_text("")
    for n in NAMES:
        (b / n).write_text(STAND_IN); (b / n).chmod(0o755)
    day = 86400
    for i, (w, hh, age) in enumerate([(1240, 760, 2), (640, 400, 3), (800, 600, 4), (1920, 1200, day), (900, 500, day + 5), (400, 700, 10 * day)]):
        png(lib / ("shot-%d.png" % i), w, hh, 40 + 30 * i, age)
    (h / ".config/nyxus/settings.json").write_text('{"schema_version":5,"look_set":"ice"}')
    (h / ".config/nyxus/screenshot.json").write_text('{"lastRegion":"300,200 1240x760"}')
    (tree / "qs-probe-t0266.qml").write_text(PROBE.replace("STEPS", json.dumps(steps)), encoding="utf-8")
    env = {"LANG": "C.UTF-8", "QML_XHR_ALLOW_FILE_READ": "1", "PATH": "%s:/usr/bin" % b, "ST": str(st), "HOME": str(h), "XDG_RUNTIME_DIR": str(x),
           "TMPDIR": str(x), "PYTHONDONTWRITEBYTECODE": "1", "NYXUS_BIN_DIR": str(b), "SHOTS": SHOTS, "WLR_BACKENDS": "headless", "WLR_LIBINPUT_NO_DEVICES": "1",
           "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/t0266", "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent/t0266",
           "WLR_RENDERER": "pixman", "NYXUS_LOOK": "ice", "QT_QPA_PLATFORM": "wayland"}
    qs, cage, randr = real("qs") or real("quickshell"), real("cage"), real("wlr-randr")
    if not qs or not cage:
        LOGS[key] = "quickshell or cage is not installed"; return
    if size and not randr:
        LOGS[key] = None; return
    cmd = [qs, "-p", str(tree / "qs-probe-t0266.qml")]
    if size:
        cmd = ["/bin/sh", "-c", '"$1" --output HEADLESS-1 --custom-mode "$2" || exit 9; shift 2; exec "$@"', "sh", randr, size] + cmd
    p = subprocess.run(["timeout", "-k", "5", "150", cage, "--"] + cmd, env=env, capture_output=True, text=True)
    LOGS[key] = p.stdout + p.stderr


def judge(key, steps):
    print("== " + key)
    log = LOGS[key]
    if log is None:
        print("  --   left out: wlr-randr is missing, the window cannot be made this small"); return
    log = re.sub(r"\x1b\[[0-9;]*m", "", log)
    seen = {}
    for line in log.splitlines():
        if "SHOWN\x1f" in line:
            f = line.split("SHOWN\x1f", 1)[1].split("\x1f"); seen[f[0]] = (f[1], f[2:])
    said = lambda u, w: w.strip() == u[1:] if u[0] == "=" else u.lower() in w.lower()
    for s in steps:
        if s["name"] not in seen:
            ok(False, s["name"] + ": the step was reached", log[-600:]); continue
        fact, words = seen[s["name"]]
        lack = [u for u in s["until"] if not any(said(u, w) for w in words)]
        ok(not lack, s["name"] + ": its words are shown", "missing %s in %s" % (lack, words))
        for n in s["no"]:
            ok(not any(said(n, w) for w in words), "%s: does not say %r" % (s["name"], n), words)
        if s["fact"]:
            ok(fact == json.dumps(s["want"], separators=(",", ":"), ensure_ascii=False), "%s: %s" % (s["name"], json.dumps(s["want"], ensure_ascii=False)), fact)
    wrong = [l for l in log.splitlines() if re.search(r"(Screenshot|Shot\w+)\.qml.*(TypeError|ReferenceError|Unable to assign|Binding loop|is not a)|ACTFAIL", l) and "RoseFace" not in l]
    ok(not wrong, key + ": the window's own files run without an error", "\n".join(wrong[:4]))


try:
    todo = [w for w in (("wide", pages("wide"), None), ("small", pages("small"), "560x510")) if not ONLY or w[0] in ONLY]
    lockp = pathlib.Path(os.environ.get("NYX_HEAVY_LOCK", str(pathlib.Path.home() / ".nyx-test" / "heavy.lock")))
    lockp.parent.mkdir(parents=True, exist_ok=True)
    with open(lockp, "w") as lk, ThreadPoolExecutor(2) as pool:
        fcntl.flock(lk, fcntl.LOCK_EX)
        for f in [pool.submit(start, *w) for w in todo]:
            f.result()
    for key, steps, _ in todo:
        judge(key, steps)
finally:
    shutil.rmtree(RUN, ignore_errors=True)
print("%d failed" % len(BAD))
sys.exit(1 if BAD else 0)
