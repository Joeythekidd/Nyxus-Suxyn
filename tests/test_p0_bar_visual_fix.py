#!/usr/bin/env python3
"""P0-BarVisualFix (T-0045): the bar's reflections, the visualizer wall, the window halo, the hero card's entrance.

Owner's two screenshots, 2026-12-18 11:37 / 11:38 PM: (1) the drive icon had no reflection and its neighbours' reflections
hung on different lines; (2) one minute later the visualizer stood at the bar's ceiling from edge to edge, through the
clock and every icon.

  1. The visualizer's gain and ceiling, as plain functions (run in node): the gain now also comes DOWN and holds the
     field's average under a limit; one column is eased under a ceiling; under a control a column is held under a much
     lower ceiling, and a low column is not touched there.
  2. The real BarSpectrum, run headless (cage) and fed a loud master through its own door (Beat.spectrum): what it
     holds, what it draws, and the bytes it uploads, with the bar's zones handed in and without, for both feeds (384
     columns and the 12-column fallback).
  3. The real Bar, run headless: every reflection of the right-hand cluster (desks, drive chip, tray, status icons)
     starts on one line, and the drive chip has one. The frozen bar's own places are what they were.
  4. The window halo (the real BorderPulse, run headless, its hyprctl batch read back): under Black from the Glass the
     resting halo has its own range, strength and falloff; the edge is the white glint into black and the halo is
     black (T-0180, the owner 12-23: no purple round the windows; they were P1-T7's velvet plum).
  5. A top pile's card comes down into place; the MediaCrest glass baseline is ratcheted (97 -> 95).
  6. A hero card and an OPEN pull-down sheet (PRP-0077; the real Toasts, PullGlance and Bus, run headless): the pile
     starts below the sheet's reach, a card that arrives never closes the sheet, and the pile comes back when it shuts.

NOT covered here, said plainly: how the halo LOOKS (a compositor shadow cannot be drawn headless), and how the two
layer surfaces stack and take focus under Hyprland (cage has no layer shell: the places are measured, not seen).

Run: PYTHONDONTWRITEBYTECODE=1 python3 tests/test_p0_bar_visual_fix.py     (exit 0 = PASS)
 or: bash scripts/run-tests.sh -k test_p0_bar_visual_fix
"""
import json, os, pathlib, re, shutil, subprocess, sys, tempfile, threading

repo = pathlib.Path(__file__).resolve().parent.parent
qs = repo / "quickshell"
bad = 0
def ok(cond, msg):
    global bad
    print(("PASS " if cond else "FAIL ") + msg)
    if not cond: bad += 1
def read(p): return (repo / p).read_text(encoding="utf-8")
def code(text): return re.sub(r"//[^\n]*", "", text)

raw_spec = read("quickshell/BarSpectrum.qml")
spec, bar, pulse, stack = (code(read("quickshell/%s.qml" % n)) for n in ("BarSpectrum", "Bar", "BorderPulse", "ToastStack"))

# ---------------------------------------------------------------- 1. the gain, the ceiling, the duck list (node)
def fn(src, name):
    i = src.find("    function %s(" % name)
    if i < 0: return "function %s() { throw new Error('BarSpectrum has no %s'); }" % (name, name)
    j = src.index("\n    }\n", i) + 6
    return src[i:j]
def num(name):
    m = re.search(r"readonly property real %s: ([0-9.]+)" % name, spec)
    return float(m.group(1)) if m else None
CROWD, KNEE, CEIL, DKNEE, DUCK = num("_crowdMax"), num("_spKnee"), num("_spCeil"), num("_duckKnee"), num("_duckCeil")
ok(None not in (CROWD, KNEE, CEIL, DKNEE, DUCK) and 0.2 <= CROWD <= 0.5 and KNEE < CEIL <= 0.80 and 0.25 <= DKNEE < DUCK <= 0.55 and DUCK < KNEE,
   "the numbers are there and sane: average limit %s, knee %s, ceiling %s; under a control: knee %s, ceiling %s" % (CROWD, KNEE, CEIL, DKNEE, DUCK))
if None in (CROWD, KNEE, CEIL, DKNEE, DUCK): CROWD, KNEE, CEIL, DKNEE, DUCK = 0.40, 0.60, 0.735, 0.38, 0.47      # so the rest can still say what it found
node = shutil.which("node")
if not node:
    ok(False, "node is not installed: the gain, ceiling and duck functions could not be run")
else:
    js = ("const root = { _crowdMax: %r, _spKnee: %r, _spCeil: %r, _duckKnee: %r, _duckCeil: %r };\n" % (CROWD, KNEE, CEIL, DKNEE, DUCK)
          + "".join("root.%s = %s;\n" % (n, re.sub(r"^\s*function \w+", "function", fn(raw_spec, n).strip())) for n in ("_gainFor", "_ceil", "_duckMask", "_ducked"))
          + r"""
const out = {};
out.quiet = root._gainFor(0.05, 0.01);          // a quiet stream: lifted, up to the 6x cap
out.silence = root._gainFor(0.01, 0.005);       // near-silence: left alone
out.peaky = root._gainFor(0.90, 0.10);          // a few bands standing out: the loudest sits at 0.88, as before
out.wall = root._gainFor(1.0, 0.95);            // a loud master, every band near full scale
out.wallMean = 0.95 * out.wall;
out.drop = root._gainFor(0.70, 0.62);           // a drop: most bands near the loudest
out.dropMean = 0.62 * out.drop;
const cs = []; for (let i = 0; i <= 100; i++) cs.push(root._ceil(i / 100));
out.ceilMax = Math.max.apply(null, cs);
out.ceilMono = cs.every(function (v, i) { return i === 0 || v > cs[i - 1]; });
out.ceilLow = cs.slice(0, 61).every(function (v, i) { return Math.abs(v - i / 100) < 1e-9; });
out.ceilStep = Math.max.apply(null, cs.map(function (v, i) { return i === 0 ? 0 : v - cs[i - 1]; }));
const m = root._duckMask([[200, 300], [900, 1000]], 1920, 384, 36);
function at(x) { return m[Math.floor(x / 1920 * 384)]; }
out.n = m.length; out.inA = at(250); out.inB = at(950); out.edge = at(203); out.far = at(600); out.near = at(318); out.justOut = at(338);
out.maxStep = Math.max.apply(null, m.map(function (v, i) { return i === 0 ? 0 : Math.abs(v - m[i - 1]); }));
out.lo = Math.min.apply(null, m); out.hi = Math.max.apply(null, m);
// a level under a control (t = 0), in the open (t = 1), and on the way out
out.lowKept = [0, 0.1, 0.25, root._duckKnee].every(function (v) { return root._ducked(v, 0) === v && root._ducked(v, 0.5) === v; });
out.tallUnder = root._ducked(root._spCeil, 0); out.fullUnder = root._ducked(1.0, 0);
out.tallOpen = root._ducked(root._spCeil, 1); out.tallHalf = root._ducked(root._spCeil, 0.5);
const ds = []; for (let i = 0; i <= 100; i++) ds.push(root._ducked(i / 100, 0));
out.duckMono = ds.every(function (v, i) { return i === 0 || v >= ds[i - 1]; });
console.log(JSON.stringify(out));
""")
    r = subprocess.run([node, "-e", js], capture_output=True, text=True)
    try: o = json.loads(r.stdout)
    except ValueError: o = None
    if o is None:
        ok(False, "the functions did not run in node: %s" % (r.stderr or r.stdout)[:300])
    else:
        ok(abs(o["quiet"] - 6.0) < 1e-9 and o["silence"] == 1.0 and abs(o["peaky"] - 0.88 / 0.90) < 1e-9,
           "gain: a quiet stream is still lifted (6x cap), near-silence is left alone, a few bands standing out still put the loudest at 0.88")
        ok(o["wall"] < 1.0 and abs(o["wallMean"] - CROWD) < 1e-9 and abs(o["dropMean"] - CROWD) < 1e-9,
           "gain: a loud master is brought DOWN (x%.2f) and a drop's average is held at the limit (was: drawn at full scale)" % o["wall"])
        ok(o["ceilMono"] and o["ceilLow"] and o["ceilMax"] < CEIL and o["ceilStep"] <= 0.0101,
           "ceiling: untouched up to the knee, then eased; louder is still taller; never past %s (a full-scale column draws at %.3f)" % (CEIL, o["ceilMax"]))
        ok(o["n"] == 384 and o["inA"] == 0 and o["inB"] == 0 and o["edge"] == 0 and o["far"] == 1.0 and o["justOut"] == 1.0
           and 0 < o["near"] < 1.0 and o["lo"] == 0 and o["hi"] == 1.0 and o["maxStep"] < 0.25,
           "duck list: 0 under a control (to its very edge), 1 in the open, eased over the ramp outside it (largest step %.3f)" % o["maxStep"])
        ok(o["lowKept"] and o["duckMono"] and DKNEE < o["tallUnder"] < DUCK and o["fullUnder"] < DUCK and o["tallOpen"] == CEIL and o["tallUnder"] < o["tallHalf"] < CEIL,
           "under a control: a low column is not touched, the tallest one (%.3f in the open) stands at %.3f, nothing passes %s; louder is still taller" % (CEIL, o["tallUnder"], DUCK))

# ---------------------------------------------------------------- the sealed runs
# scripts/run-tests.sh puts stand-ins first on PATH for system tools (each prints TRIPWIRE, exits 97). These runs need the REAL cage and qs, taken
# by full path past a stand-in (the same rule as tests/test_p1t8_bar_live_stage.py). Own HOME and runtime folder, no session or system bus.
def real(tool):
    for d in os.environ.get("PATH", "/usr/bin").split(os.pathsep):
        p = os.path.join(d or ".", tool)
        try:
            if os.path.isfile(p) and os.access(p, os.X_OK) and b"TRIPWIRE" not in open(p, "rb").read(256): return p
        except OSError: pass
    return None

# cage has no layer shell: in the COPY, the Bar's PanelWindow becomes a plain window (its layer-shell-only lines dropped), so it is laid out and
# can be measured. Two stand-ins in the copy only, because the sealed run has no drive and no tray host: the drive chip is shown, and the tray
# holds two symbolic icons. Nothing else in the copy is changed.
DROP0 = re.compile(r"^    (anchors|margins|mask|exclusiveZone|exclusionMode|WlrLayershell)\b[.\w]*\s*[:{]")
TRAY = ('model: [{ id: "t45-kbd", icon: "file:///usr/share/icons/Adwaita/symbolic/devices/input-keyboard-symbolic.svg" }, '
        '{ id: "t45-phone", icon: "file:///usr/share/icons/Adwaita/symbolic/devices/phone-symbolic.svg" }]')
def floatify(tree):
    p = tree / "Bar.qml"; res = []; depth = 0; skipping = False
    for line in p.read_text(encoding="utf-8").split("\n"):
        if skipping:
            depth += line.count("{") - line.count("}")
            if depth <= 0: skipping = False
            continue
        if line.startswith("PanelWindow {"): res.append("FloatingWindow {"); continue
        if DROP0.match(line) and not line.lstrip().startswith("//"):
            depth = line.count("{") - line.count("}"); skipping = depth > 0
            continue
        res.append(line)
    text = "\n".join(res)
    text, n1 = re.subn(r"visible: UsbWatch\.devices\.length > 0", "visible: true", text)
    text, n2 = re.subn(r"model: SystemTray\.items \? SystemTray\.items\.values : \[\]", TRAY, text)
    p.write_text(text, encoding="utf-8")
    return n1 == 1 and n2 == 1

HEAD = "import Quickshell\nimport Quickshell.Io\nimport QtQuick\nShellRoot {\n    id: root\n"
ZONES = "[[14, 330], [575, 705], [960, 1262]]"
ENTRY_VIZ = HEAD + r"""
    property int n: 0
    property int wide: 384
    property bool peaks: false
    FloatingWindow { id: w0; color: "#0A0A0B"; implicitWidth: 1280; implicitHeight: 720
        BarSpectrum { id: spZ; x: 0; y: 100; width: 1280; height: 84; keepOut: %s; peakH: 76 }
        BarSpectrum { id: spO; x: 0; y: 300; width: 1280; height: 84; peakH: 76 }
    }
    BorderPulse { id: bp }
    // a loud master: every band between 0.90 and 1.0, moving
    Timer { interval: 21; repeat: true; running: true; onTriggered: {
        root.n++; var a = new Array(root.wide);
        for (var i = 0; i < root.wide; i++) a[i] = Math.max(0, Math.min(1, 0.95 + 0.05 * Math.sin(i * 0.11 + root.n * 0.31)));
        // ... or a low field with one band in sixteen at full scale: single bands standing out, not a wall
        if (root.peaks) for (var j = 0; j < root.wide; j++) a[j] = (j %% 16 === 8) ? 1.0 : 0.12;      // the doubled sign: this text goes through Python's string formatting once
        Beat.spectrum = a;
    } }
    function bytes(sp) {
        var fxi = null, k = sp.children;
        for (var i = 0; i < k.length; i++) if (k[i].specN !== undefined) fxi = k[i];
        if (!fxi) return [];
        var names = ["sp0", "sp1", "sp2", "sp3", "sp4", "sp5", "sp6", "sp7"], out = [];
        for (var m = 0; m < 8; m++) {
            var q = fxi[names[m]];
            var f = [q.m11, q.m12, q.m13, q.m14, q.m21, q.m22, q.m23, q.m24, q.m31, q.m32, q.m33, q.m34, q.m41, q.m42, q.m43, q.m44];
            for (var j = 0; j < 16; j++) { var v = Math.round(f[j]); out.push((v >> 16) & 255, (v >> 8) & 255, v & 255); }
        }
        return out;
    }
    function stat(a) { var mx = 0, s = 0; for (var i = 0; i < a.length; i++) { if (a[i] > mx) mx = a[i]; s += a[i]; } return [Math.round(mx * 1000) / 1000, Math.round(s / Math.max(1, a.length) * 1000) / 1000]; }
    function say(step) {
        console.log("P0BAR " + JSON.stringify({ step: step, live: spZ.live, feed: spZ.levels.length, held: root.stat(spZ._held), disp: root.stat(spZ._disp),
            zN: spZ._specN, oN: spO._specN, z: root.bytes(spZ).slice(0, spZ._specN), o: root.bytes(spO).slice(0, spO._specN),
            oDisp: root.stat(spO._disp), batch: bp._lastBatch, bleed: Theme.mxBleed }));
    }
    property var plan: [
        [2200, function () { root.say("wall-384"); root.wide = 12; }],
        [1500, function () { root.say("wall-12"); root.wide = 384; root.peaks = true; }],
        [2600, function () { root.say("peaks"); }],
        [200,  function () { Qt.quit(); }]
    ]
    property int at: 0
    Timer { id: step; interval: root.plan[0][0]; running: true
        onTriggered: { var p = root.plan[root.at]; p[1](); root.at++; if (root.at < root.plan.length) { step.interval = root.plan[root.at][0]; step.start(); } } }
}
""" % ZONES
ENTRY_BAR = HEAD + r"""
    Bar { id: bar0; screen: Quickshell.screens[0] }
    Timer { interval: 400; running: true; onTriggered: Bus.barHeld = true }     // the quiet bar shows its icons while held (its own door)
    // every Reflection / TileFall in the bar's window: where its top edge is, measured UP from the window's bottom edge
    function walk(it, acc) {
        if (!it) return;
        var nm = String(it);
        if (nm.indexOf("Reflection") === 0 || nm.indexOf("TileFall") === 0) {
            var p = it.mapToItem(null, 0, 0);
            acc.push({ t: nm.split("_")[0], x: Math.round(p.x * 10) / 10, w: Math.round(it.width * 10) / 10, top: Math.round((bar0.height - p.y) * 10) / 10,
                       h: Math.round(it.height * 10) / 10, vis: it.visible });
            return;
        }
        var k = it.children;
        for (var i = 0; i < k.length; i++) root.walk(k[i], acc);
    }
    Timer { interval: 3200; running: true; onTriggered: {
        var acc = []; root.walk(bar0.contentItem, acc);
        console.log("P0BAR " + JSON.stringify({ step: "bar", barW: bar0.width, line: bar0.fallLine === undefined ? null : bar0.fallLine, keep: BarGeo.keepOut, falls: acc }));
        Qt.quit();
    } }
}
"""

ENTRY_HERO = HEAD + r"""
    PullGlance { id: pg }
    Toasts { id: toasts }
    function top() {
        var c = toasts.heroPile.cardAt(0);
        if (!c) return null;
        return Math.round(c.mapToItem(toasts.heroWindow.contentItem, 0, 0).y * 10) / 10;
    }
    function card(t) { toasts.heroPile.push({ summary: t, body: "5% left. Plug in now.", appName: "Power", urgency: "critical", at: Date.now() }); }
    function say(step) {
        console.log("P0BAR " + JSON.stringify({ step: step, open: Bus.pullDownOpen, reach: Bus.pullDownSheetH === undefined ? -1 : Bus.pullDownSheetH, cards: toasts.heroPile.count, top: root.top(),
            winH: toasts.heroWindow.implicitHeight, room: toasts.heroWindow.dropRoom === undefined ? -1 : toasts.heroWindow.dropRoom,      // -1: an old tree has no such number (the checks then fail, they do not crash)
            scrH: toasts.screen ? toasts.screen.height : 0 }));
    }
    property var plan: [
        [1500, function () { root.card("Battery critically low"); }],
        [900,  function () { root.say("card"); Bus.pullDownOpen = true; }],
        [1000, function () { root.say("sheet-open"); root.card("Second warning"); }],
        [900,  function () { root.say("second-card"); Bus.pullDownOpen = false; }],
        [80,   function () { root.say("closing"); }],
        [1100, function () { root.say("shut"); Qt.quit(); }]
    ]
    property int at: 0
    Timer { id: step; interval: root.plan[0][0]; running: true
        onTriggered: { var p = root.plan[root.at]; p[1](); root.at++; if (root.at < root.plan.length) { step.interval = root.plan[root.at][0]; step.start(); } } }
}
"""

def run(entry, flo):
    at = {tool: real(tool) for tool in ("cage", "qs")}
    for tool in at:
        if not at[tool]: return None, "%s is not installed" % tool
    work = pathlib.Path(tempfile.mkdtemp(prefix="p0bar-"))
    try:
        tree = work / "tree"
        shutil.copytree(qs, tree, ignore=shutil.ignore_patterns("__pycache__", "*.bak*", ".git"))
        if flo and not floatify(tree): return None, "the Bar's drive chip or tray model was not found for the stand-ins"
        (tree / "zz_p0bar.qml").write_text(entry, encoding="utf-8")
        home, rt = work / "h", work / "r"
        (home / ".config/nyxus").mkdir(parents=True); rt.mkdir(mode=0o700)
        (home / ".config/nyxus/settings.json").write_text(json.dumps({"schema_version": 5}))
        # Silent stand-ins, first on this run's PATH only: the run must not hear this machine's backlight (see test_p1t8), and BorderPulse's
        # hyprctl must reach no compositor (its batch is read back from the object instead).
        (work / "bin").mkdir()
        for tool in ("nyxus-brightness", "udevadm", "hyprctl"):
            (work / "bin" / tool).write_text("#!/bin/sh\nexit 0\n"); (work / "bin" / tool).chmod(0o755)
        env = {"LANG": "C.UTF-8", "PATH": "%s%s%s" % (work / "bin", os.pathsep, os.environ.get("PATH", "/usr/bin")), "HOME": str(home), "XDG_RUNTIME_DIR": str(rt),
               "PYTHONDONTWRITEBYTECODE": "1", "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/p0bar-system-bus",
               "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent/p0bar-bus", "WLR_BACKENDS": "headless",
               "WLR_LIBINPUT_NO_DEVICES": "1", "WLR_RENDERER": "pixman", "QT_QPA_PLATFORM": "wayland", "QT_WAYLAND_DISABLE_WINDOWDECORATION": "1"}
        r = subprocess.run(["timeout", "-k", "5", "60", at["cage"], "--", at["qs"], "-p", str(tree / "zz_p0bar.qml")], env=env, capture_output=True, text=True)
        log = re.sub(r"\x1b\[[0-9;]*m", "", r.stdout + r.stderr)
        if os.environ.get("P0BAR_LOG"):          # keep the run's full log for a reader: P0BAR_LOG=/some/prefix
            open("%s-%s.log" % (os.environ["P0BAR_LOG"], "bar" if flo else ("hero" if "heroPile" in entry else "viz")), "w").write(log)
        out = {}
        for m in re.finditer(r"P0BAR (\{.*\})", log):
            d = json.loads(m.group(1)); out[d["step"]] = d
        errs = [l for l in log.split("\n") if re.search(r"(ReferenceError|TypeError|is not a type|is not defined|Cannot assign|Failed to load configuration)", l)
                and re.search(r"(Bar|BarSpectrum|BorderPulse|Toasts|ToastStack|PullGlance|Bus|zz_p0bar)\.qml", l)]
        return out, "\n".join(errs[:5])
    finally:
        shutil.rmtree(work, ignore_errors=True)

res = {}
def go(name, entry, flo): res[name] = run(entry, flo)
th = [threading.Thread(target=go, args=("viz", ENTRY_VIZ, False)), threading.Thread(target=go, args=("bar", ENTRY_BAR, True)),
      threading.Thread(target=go, args=("hero", ENTRY_HERO, False))]
for t in th: t.start()
for t in th: t.join()

# ---------------------------------------------------------------- 2. the real BarSpectrum under a loud master
zones = json.loads(ZONES)
def col_x(j, n): return (j + 0.5) / n * 1280
def inside(x): return any(a + 4 <= x <= b - 4 for a, b in zones)
def open_(x): return all(x < a - 44 or x > b + 44 for a, b in zones)
viz, err = res["viz"]
if viz is None:
    ok(False, "the real BarSpectrum run could not start: %s" % err)
else:
    ok(err == "", "the real BarSpectrum and BorderPulse load and run with no QML error in them %s" % err)
    ok(set(viz) == {"wall-384", "wall-12", "peaks"}, "all three readings came back from the run (%s)" % sorted(viz))
    pk = viz.get("peaks")
    if pk:
        # the wall never reaches the single column's ceiling (the average limit holds it lower), so the ceiling needs its own feed:
        # one band in sixteen at full scale over a low field. Before, such a band was drawn at the bar's full height.
        ok(pk["held"][1] < CROWD and pk["held"][0] > 0.8, "peaks: single bands over a low field are NOT brought down by the average limit (held: loudest %.3f, average %.3f)" % (pk["held"][0], pk["held"][1]))
        ok(KNEE + 0.05 < pk["disp"][0] <= CEIL and KNEE + 0.05 < pk["oDisp"][0] <= CEIL,
           "peaks: the tallest drawn column is eased under the ceiling %.3f (it stands at %.3f; on ship this feed is drawn at 1.0, and with the new gain alone at about 0.92)" % (CEIL, pk["disp"][0]))
    for step, feed in (("wall-384", 384), ("wall-12", 12)):
        d = viz.get(step)
        if not d: continue
        z = [b / 255.0 for b in d["z"]]; o = [b / 255.0 for b in d["o"]]
        ok(d["live"] is True and d["feed"] == feed, "%s: the field is live on the %d-column feed" % (step, feed))
        ok(d["held"][1] <= CROWD + 0.03 and d["held"][0] <= CROWD + 0.08,
           "%s: every band came in at 0.90..1.0; held after the gain: loudest %.3f, average %.3f (limit %.2f; it was drawn at full scale)" % (step, d["held"][0], d["held"][1], CROWD))
        ok(0.3 < d["disp"][0] <= CEIL and 0.3 < d["oDisp"][0] <= CEIL, "%s: no drawn column passes the ceiling %.3f (tallest %.3f); the field is still up" % (step, CEIL, d["disp"][0]))
        ok(d["zN"] == 384 and len(z) == 384, "%s: with zones handed in, the upload is 384 columns wide whatever the feed (%d)" % (step, d["zN"]))
        ok(d["oN"] == feed and len(o) == feed, "%s: with no zones, the upload is the feed's own width, as before (%d)" % (step, d["oN"]))
        if len(z) == 384 and len(o) == feed:
            zin = [v for j, v in enumerate(z) if inside(col_x(j, 384))]; zop = [v for j, v in enumerate(z) if open_(col_x(j, 384))]
            ok(len(zin) > 100 and len(zop) > 40 and DKNEE < max(zin) <= DUCK + 0.005 and min(zop) >= 0.97 * min(o) and min(zop) > max(zin) + 0.05,
               "%s: uploaded columns under the launcher / clock / tray stand at most %.3f (ceiling there %.2f), in the open at least %.3f" % (step, max(zin), DUCK, min(zop)))
            import math
            want = DKNEE + (DUCK - DKNEE) * (1 - math.exp(-(d["disp"][0] - DKNEE) / (DUCK - DKNEE)))      # _ducked(tallest, 0), worked here
            ok(abs(max(zin) - want) < 0.012, "%s: the upload loop's own copy of that sum gives what _ducked gives (%.3f, worked here %.3f)" % (step, max(zin), want))
            ok(max(abs(z[j] - z[j - 1]) for j in range(1, 384)) < 0.12, "%s: the field comes back from a control without a step (largest column-to-column %.3f)"
               % (step, max(abs(z[j] - z[j - 1]) for j in range(1, 384))))
            ok(max(o) <= CEIL + 0.01 and min(o) > 0.3, "%s: with no zones nothing is ducked, and it is still under the ceiling (%.3f .. %.3f)" % (step, min(o), max(o)))

# ---------------------------------------------------------------- 3. the real Bar: one line for the right-hand cluster's reflections
b, err = res["bar"]
if b is None:
    ok(False, "the real Bar run could not start: %s" % err)
else:
    ok(err == "", "the real Bar loads and runs with no QML error in it %s" % err)
    d = b.get("bar") or {}
    keep = d.get("keep") or []; falls = [f for f in d.get("falls", []) if f["vis"]]
    ok(len(keep) == 6 and d.get("line") is not None, "the bar reports its six zones and its fall line (%s, line %s)" % (len(keep), d.get("line")))
    if len(keep) == 6:
        desks, tray, gauge = keep[2], keep[3], keep[4]
        right = [f for f in falls if f["t"] == "Reflection" and f["x"] >= desks[0] - 1]
        tops = sorted(set(f["top"] for f in right))
        ok(len(right) >= 5 and len(tops) == 1, "all %d reflections of desks / drive chip / tray / status icons start on ONE line (tops, px above the bar's bottom: %s)" % (len(right), tops))
        ok(len(tops) == 1 and abs(tops[0] - d["line"]) < 0.01 and tops[0] == 26, "that line is the bar's fallLine, where the status icons' reflection already began (26 px up)")
        usb = [f for f in right if tray[0] - 1 <= f["x"] and f["x"] + f["w"] <= tray[0] + 23]
        ok(len(usb) == 1 and usb[0]["h"] > 8, "the drive chip has a reflection (it had none): %s" % usb)
        ok(len([f for f in right if tray[0] - 1 <= f["x"] <= tray[1]]) == 3 and len([f for f in right if gauge[0] - 1 <= f["x"] <= gauge[1]]) == 1,
           "tray: the drive chip's and both icons'; status icons: theirs, where it was")
        left = sorted(set((f["t"], f["top"]) for f in falls if f["x"] < desks[0] - 1))
        ok(left == [["Reflection", 15], ["TileFall", 12], ["TileFall", 16]] or left == [("Reflection", 15), ("TileFall", 12), ("TileFall", 16)],
           "Start, the launcher tiles and the clock keep their own falls exactly where they were (%s)" % left)
# the frozen bar: nothing that stands on it moved
ok("implicitHeight: Theme.chromeH + bar.dissolveH + bar.captionAir" in bar and "exclusiveZone: Theme.chromeH" in bar,
   "the bar window's height and reserved zone are what they were")
for name, margin, height in (("desks", 24, 26), ("tray", 24, 26), ("gauge", 18, 44)):
    seg = bar[bar.index("id: %s\n" % name):][:700]
    ok(re.search(r"bottomMargin: %d\b" % margin, seg) is not None and re.search(r"\n\s*height: %d\n" % height, seg) is not None,
       "%s stands where it stood (%d px up, %d px tall): only reflections moved" % (name, margin, height))
ok("readonly property int reflectGap: 6" in bar and "readonly property int barTrayPx:  22" in bar
   and re.search(r"readonly property real fallLine: gauge\.anchors\.bottomMargin \+ \(gauge\.height - vitalsRow\.height\) / 2 - bar\.reflectGap", bar) is not None,
   "the line is derived from the status icons' own place and the bar's one gap, not typed as a number")
ok(re.search(r"sourceSize\.width: bar\.barTrayPx\s*sourceSize\.height: bar\.barTrayPx\s*smooth: true\s*fillMode: Image\.PreserveAspectFit\s*source: trayIcon\.source", bar) is not None,
   "a tray icon's reflection is drawn at the icon's own size (it was still 17 px)")
ok(re.search(r"for \(let up = it\.parent; up && up !== bar\.contentItem; up = up\.parent\)\s*void \(up\.x \+ up\.width\);", bar) is not None,
   "the keep-out list also follows a zone's parents (PRP-0068; not reproduced, see the submit note)")

# ---------------------------------------------------------------- 4. the window halo
ok(re.search(r"readonly property int haloRange: (\d+)", pulse) is not None and re.search(r"readonly property int haloAlpha: 0x([0-9a-f]{2})", pulse) is not None
   and re.search(r"readonly property int haloPower: (\d)", pulse) is not None, "BorderPulse: the resting halo has its own three numbers")
ok('parts = ["rgba(ffffff" + Math.round(255 * (0.62 + 0.14 * (1 - t) + 0.24 * k)).toString(16).padStart(2, "0") + ")", "rgba(ffffff1a)", "rgba(050407ff)"];' in pulse
   and 'const inBleed = "rgba(0504078c) rgba(05040754)";' in pulse and 'const shCol = bleed ? "050407" :' in pulse,
   "the focused edge's three stops (white into Onyx), the unfocused edge and the black halo are what they were before P1-T7 (T-0180)")
if viz and viz.get("wall-384"):
    batch, bleed = viz["wall-384"]["batch"], viz["wall-384"]["bleed"]
    def grab(rx, dflt):
        m = re.search(rx, pulse); return m.group(1) if m else dflt
    hr = int(grab(r"haloRange: (\d+)", "0")); ha = grab(r"haloAlpha: 0x([0-9a-f]{2})", "00"); hp = grab(r"haloPower: (\d)", "0")
    ok(bleed is True, "the sealed run is in the shipped look (Black from the Glass)")
    ok("keyword general:col.active_border rgba(ffffffc2) rgba(ffffff1a) rgba(050407ff) 45deg ;" in batch
       and "keyword general:col.inactive_border rgba(0504078c) rgba(05040754) 135deg ;" in batch and "keyword general:border_size 2 ;" in batch,
       "the batch BorderPulse sends: the edge is the white glint into black, 2 px (T-0180; it was white into velvet plum)")
    ok(("keyword decoration:shadow:range %d ;" % hr) in batch and ("keyword decoration:shadow:render_power %s ;" % hp) in batch
       and ("keyword decoration:shadow:color rgba(050407%s) ;" % ha) in batch and "keyword decoration:shadow:color_inactive rgba(050407" in batch,
       "the batch BorderPulse sends: the resting halo is black at range %d, strength 0x%s, falloff %s (it was the probed 0x18..0x5a over 22, falloff 3)" % (hr, ha, hp))
    ok(22 < hr <= 36 and 0x5a < int(ha, 16) <= 0x90 and hp == "2", "wider and fuller than it was, and under the 36 px the Sept. audit called too loud")
ok(re.search(r"\(bleed \? root\.haloPower : 3\)", pulse) is not None and "const restRange = bleed ? root.haloRange : root._restRange;" in pulse
   and "const restAlpha = bleed ? root.haloAlpha : root._restAlpha;" in pulse, "the other looks keep the probed glow and the config's falloff of 3")

# ---------------------------------------------------------------- 5. the hero card's entrance, the baseline
ok(re.search(r"y: \(slot\.shown \|\| stack\.still\) \? 0 : \(stack\.atTop \? -Theme\.openRisePx : Theme\.openRisePx\)", stack) is not None,
   "a top pile's card comes DOWN into place (-openRisePx); a bottom pile's still rises; reduced motion still moves nothing")
base = json.loads(read("quickshell/scripts/one-surface-baseline.json"))
ok(base["files"]["MediaCrest.qml"].get("glass") == 1 and base["_totals"]["glass"] == 98, "one-surface baseline: MediaCrest glass 3 -> 1, total 97 -> 95, 96 with the NmAgent.qml sheet (T-0108), 97 with the glass planet (T-0177), 98 with the card of the Board widgets (T-0259)")

# ---------------------------------------------------------------- 6. a hero card and an open pull-down sheet
toasts_src, glance, bus = code(read("quickshell/Toasts.qml")), code(read("quickshell/PullGlance.qml")), code(read("quickshell/Bus.qml"))
ok("property real pullDownSheetH: 0" in bus and 'property string pullDownScreen: ""' in bus
   and 'Binding { target: Bus; property: "pullDownSheetH"; value: pd.open ? (pd._sheet ? pd._sheet.sheetH : 320) : 0 }' in glance and "property var _sheet: body.item" in glance
   and 'Binding { target: Bus; property: "pullDownScreen"; value: pd.screen ? String(pd.screen.name || "") : "" }' in glance,
   "the open sheet says how far down it reaches and on which screen (Bus.pullDownSheetH / pullDownScreen, written by PullGlance)")
ok(re.search(r"Bus\.pullDownOpen\s*=", toasts_src) is None and not re.search(r"heroPile|heroStack|stageAlarm|onUrgent|onNotified", glance),
   "nothing in Toasts closes the sheet, and the sheet does not listen for cards: a card can never fold it away")
ok(re.search(r"readonly property real dropWant: \(Bus\.pullDownOpen && Bus\.pullDownSheetH > 0 && hero\._sheetHere\(\)\)\s*\? hero\._fit\(Bus\.pullDownSheetH, hero\._scr \? Number\(hero\._scr\.height \|\| 0\) : 0, hero\.pileH\) : 0", toasts_src) is not None
   and 'return Bus.pullDownScreen === "" || mine === "" || Bus.pullDownScreen === mine;' in toasts_src
   and "mask: Region { item: heroStack.count > 0 ? heroStack : null }" in toasts_src,
   "the pile steps down only for a sheet that is open on its own screen, and the window still takes clicks on the pile alone")
h, err = res["hero"]
if h is None:
    ok(False, "the real Toasts + PullGlance run could not start: %s" % err)
else:
    ok(err == "", "the real Toasts, PullGlance and Bus load and run with no QML error in them %s" % err)
    ok(set(h) == {"card", "sheet-open", "second-card", "closing", "shut"}, "all five readings came back (%s)" % sorted(h))
    if len(h) == 5:
        c, o, s2, cl, sh = (h[k] for k in ("card", "sheet-open", "second-card", "closing", "shut"))
        ok(c["cards"] == 1 and c["open"] is False and c["reach"] == 0 and c["top"] is not None and c["room"] == 0,
           "sheet shut: the hero card is in its usual place (top %s px), the sheet reports no reach" % c["top"])
        # T-0248: the sheet is a glance of the whole day now and reaches further down; under cage's 720 px screen one card
        # no longer fits below it, and the step is cut by the same rule as for two cards (the pile stays on the screen)
        fit1 = o["reach"] if not o.get("scrH") else max(0, min(o["reach"], o["scrH"] - c["winH"]))
        ok(o["open"] is True and o["reach"] > 100 and abs((o["top"] - c["top"]) - fit1) <= 1 and o["winH"] - c["winH"] == fit1,
           "sheet open (%s px down, screen %s px tall): the card now starts %s px lower (%s), and its window has the room"
           % (o["reach"], o.get("scrH"), o["top"] - c["top"], "clear of it" if fit1 == o["reach"] else "as far as the screen lets it"))
        # two cards may not fit under the sheet on this run's screen (720 px tall under cage): then the step is cut so the pile stays on the screen
        pile2 = sh["winH"]; fit2 = o["reach"] if not s2["scrH"] else max(0, min(o["reach"], s2["scrH"] - pile2))
        ok(s2["open"] is True and s2["cards"] == 2 and s2["reach"] == o["reach"], "a second card arrives while the sheet is open: the sheet STAYS open (a card never closes it)")
        ok(s2["room"] == fit2 and abs(s2["top"] - (c["top"] + fit2)) <= 1 and (not s2["scrH"] or s2["winH"] <= s2["scrH"]),
           "two cards: the pile stands %s px down (reach %s, screen %s px tall), so the last card is still on the screen (window %s px)" % (s2["room"], o["reach"], s2["scrH"], s2["winH"]))
        ok(cl["open"] is False and cl["reach"] == 0 and cl["room"] == s2["room"] and cl["winH"] == s2["winH"],
           "the sheet shuts: the window keeps its room while the pile comes back up (no card is cut on the way)")
        ok(sh["room"] == 0 and abs(sh["top"] - c["top"]) <= 1 and sh["winH"] == s2["winH"] - s2["room"] and sh["cards"] == 2,
           "1.1 s later the pile is back in its usual place (top %s) and the window has given the room back" % sh["top"])
if node:
    m = re.search(r"\n        function _fit(\(reach, screenH, pileH\) \{.*?\n        \})\n", read("quickshell/Toasts.qml"), re.S)      # it is one level deeper than fn() looks
    r = subprocess.run([node, "-e", "const f = function %s;\nconsole.log(JSON.stringify([f(412, 1080, 268), f(412, 768, 436), f(412, 768, 268), f(412, 0, 436), f(412, 400, 436)]));"
                        % (m.group(1) if m else "() { throw new Error('Toasts.qml has no _fit'); }")], capture_output=True, text=True)
    ok(r.stdout.strip() == "[412,332,412,412,0]", "the step on a tall screen is the sheet's whole reach; on a 768 px screen with two cards it is cut to what fits (332); never negative (%s)" % (r.stdout.strip() or r.stderr[:200]))

print("\n%s  (%d failed)" % ("PASS" if bad == 0 else "FAIL", bad))
sys.exit(1 if bad else 0)
