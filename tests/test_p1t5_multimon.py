#!/usr/bin/env python3
"""P1-T5: an HDMI monitor is a monitor. Holds five things:

  1. Prefs.qml answers "which screen is the television" in ONE place (isTvName / isTvScreen): every screen in an
     arcade session; an HDMI* output for the moment before settings are read; the output `tv_screen` names ("none"
     = none at all); otherwise none (T-0038: the old "any HDMI* while the Floor is enabled" guess is gone, so a legacy
     floor_enabled=true in settings.json blanks nothing). `tv_screen` is one of Prefs' own stored settings and ships empty. Prefs does not name the
     settings-store singleton (that made a ring: Prefs -> store -> Theme -> Prefs, and a second reader to wait on).
  2. Every surface that asked "does this name start with HDMI" asks Prefs: the bar, the bar seam's screen list, Frost,
     the pull-down (both forms), the two window work areas, the Floor, the media crest, the sky's foreground. The
     seam's filter is still in shell.qml's model, not in BarSeam's `visible` (TRK-4214). The bar's change is one line.
  3. Nothing in scope is pinned to `Quickshell.screens[0]` or picks "the first non-HDMI": the pull-down, the widget
     board, Station's map, the Settings room hero and Theme's dpr / fontDpi take Prefs.deskScreen.
  4. Theme.qml has the per-window grid helpers (dprFor, hairFor, pxFor, screenScale) and none of it attaches `Screen.`
     (settings-freeze-1212).
  5. REAL EXECUTION: the function bodies of isTvName, _cleanName, dprFor, hairFor, pxFor and screenScale are taken
     out of the QML as written and RUN (node), over the cases that matter: names with spaces, "none", a value that is
     not text, settings not read yet; ratios null / undefined / 0 / NaN / Infinity / 1 / 1.25 / 1.5 / 2; the four
     screen sizes. Without node those lines say NOTE, not PASS.

Reads repo files only: no shell, no display. A full load of the shell is tests/qs-loadtest.sh's job."""
import json, pathlib, re, shutil, subprocess, sys

repo = pathlib.Path(__file__).resolve().parent.parent
qs = repo / "quickshell"
bad = 0
def ok(c, m):
    global bad
    print(("PASS " if c else "FAIL ") + m); bad += 0 if c else 1
def note(m): print("NOTE " + m)
def code(name):
    """A QML file with its // and /* */ comments taken out (strings left alone: none in scope holds '//')."""
    t = (qs / name).read_text(encoding="utf-8")
    t = re.sub(r"/\*.*?\*/", "", t, flags=re.S)
    return "\n".join(re.sub(r"(?<![:\"'])//.*$", "", l) for l in t.split("\n"))
FILES = ("Prefs.qml", "Theme.qml", "Bar.qml", "shell.qml", "Frost.qml", "PullGlance.qml", "Widgets.qml", "AppWindow.qml",
         "Settings.qml", "BarSeam.qml", "MediaCrest.qml", "SkyForeground.qml", "Station.qml", "SetRoomHero.qml")
src = {n: code(n) for n in FILES}
prefs, theme = src["Prefs.qml"], src["Theme.qml"]

# ---------------------------------------------------------------- 1. the one answer, from Prefs' own file reader
ok(re.search(r'property string tv_screen: ""', prefs) is not None and "floor_enabled" not in prefs and "floorEnabled" not in prefs,
   "Prefs: `tv_screen` is a stored setting in Prefs' own adapter and ships empty; the old floor_enabled is neither declared nor read (T-0038)")
ok("readonly property var _stored: adapter" in prefs and "readonly property string tvScreen: prefs._cleanName(prefs._stored.tv_screen)" in prefs,
   "Prefs: tvScreen comes through one handle on that adapter (one reader, one moment)")
ok("SettingsStore" not in prefs, "Prefs.qml: no code names the SettingsStore singleton (no Prefs -> store -> Theme -> Prefs ring, no second reader)")
ok('function _cleanName(v) { return typeof v === "string" ? v.trim() : ""; }' in prefs, "Prefs._cleanName: text is trimmed, anything else is no name")
# P1-T7 (12-18): the rule for one name moved, unchanged, into _tvByRule; isTvName is the rule, then
# "the last screen standing is a desktop screen" (tests/test_p1t7_velvet_bodies.py runs that part).
m = re.search(r"function _tvByRule\(n\) \{(.*?)\n    \}", prefs, re.S)
body = m.group(1) if m else ""
lines = [l.strip() for l in body.split("\n") if l.strip()]
want = ['if (!prefs._settingsRead) return n.indexOf("HDMI") === 0;',
        'return prefs.tvScreen !== "" && prefs.tvScreen.toLowerCase() !== "none" && n === prefs.tvScreen;']
m2 = re.search(r"function isTvName\(name\) \{(.*?)\n    \}", prefs, re.S)
head = [l.strip() for l in (m2.group(1) if m2 else "").split("\n") if l.strip()][:2]
ok(lines == want and head == ['const n = String(name || "");', 'if (n === "" || !prefs._tvByRule(n)) return false;'],
   "Prefs.isTvName: the rule (_tvByRule): HDMI* held back until settings are read; then the named output and only it (\"none\" = none); else no (no HDMI* guess, T-0038)")
ok("onLoaded: prefs._afterRead(settingsFile.text())" in prefs and re.search(r"function _afterRead\(text\) \{.*?\n        prefs\._settingsRead = true;\n    \}", prefs, re.S) is not None and "onLoadFailed: prefs._settingsRead = true" in prefs,
   "Prefs._settingsRead turns true whether settings.json was read or is missing (so the hold-back always ends)")
ok('function isTvScreen(scr) { return prefs.isTvName(scr ? scr.name : ""); }' in prefs,
   "Prefs.isTvScreen(scr): the same answer for anything with a name (a screen, a WinCtl monitor row), false for none")
ok(prefs.count('indexOf("HDMI")') == 1 and body.count('indexOf("HDMI")') == 1, "Prefs.isTvName: the one function where an output name is compared with HDMI")
m = re.search(r"readonly property var deskScreen: \{(.*?)\n    \}", prefs, re.S)
ds = m.group(1) if m else ""
ok("const all = Quickshell.screens;" in ds and "if (!prefs.isTvScreen(all[i])) return all[i];" in ds
   and "return all.length > 0 ? all[0] : null;" in ds,
   "Prefs.deskScreen: the first screen that is not the TV; the first screen when every one is; null with none")

# ---------------------------------------------------------------- 2. everyone asks Prefs
asks = {"Bar.qml": "readonly property bool onTv: Prefs.isTvScreen(bar.screen)", "shell.qml": "if (!Prefs.isTvScreen(s))",
        "Frost.qml": "visible: win.on && !Prefs.isTvScreen(win.screen)",
        "PullGlance.qml": "readonly property bool onTv: Prefs.isTvScreen(pd.screen)", "AppWindow.qml": "const barHere = !Prefs.isTvScreen(m);",
        "Settings.qml": "const barHere = !Prefs.isTvScreen(m);",
        "MediaCrest.qml": "readonly property bool onTv: Prefs.isTvScreen(root.screen)", "SkyForeground.qml": "readonly property bool onTv: Prefs.isTvScreen(root.screen)"}
for f, line in asks.items():
    ok(src[f].count(line) == 1 and 'indexOf("HDMI")' not in src[f], "%s: asks Prefs.isTvScreen, and tests no name against \"HDMI\"" % f)
for f in ("AppWindow.qml", "Settings.qml"):
    ok("h: Prefs.isTvScreen(s) ? s.height : s.height - Theme.chromeH }" in src[f],
       "%s: with no compositor figures, the bar comes off the screen's height only where the bar is" % f)
seam = re.search(r"readonly property var barSeamScreens: \{(.*?)\n    \}", src["shell.qml"], re.S)
ok(seam is not None and "Prefs.isTvScreen(s)" in seam.group(1) and "isTvScreen" not in src["BarSeam.qml"] and "HDMI" not in src["BarSeam.qml"],
   "the bar seam: TV screens are filtered out of shell.qml's model; BarSeam itself reads no TV gate (TRK-4214)")
ok("visible: !bar.onTv && !Prefs.arcadeMode" in src["Bar.qml"], "Bar.qml: its `visible` line is as it was")
ok("visible: root.shown && !root.onTv && !Prefs.arcadeMode" in src["MediaCrest.qml"], "MediaCrest.qml: its `visible` line is as it was")

# ---------------------------------------------------------------- 3. nothing pinned to the first screen
for f in ("PullGlance.qml", "Widgets.qml", "Theme.qml", "Station.qml", "SetRoomHero.qml"):
    ok(re.search(r"Quickshell\.screens\s*\[\s*0\s*\]", src[f]) is None and re.search(r"\bss\[0\]", src[f]) is None,
       "%s: no `Quickshell.screens[0]`" % f)
ok(src["PullGlance.qml"].count("readonly property var screen: Prefs.deskScreen") == 1,
   "the pull-down glance: on Prefs.deskScreen (the old PullDown sheet was archived in T-0017)")
w = src["Widgets.qml"]; i = w.find("screen: Prefs.deskScreen")
ok(i > 0 and "SurfaceKeeper { id: winKeep; window: win }" in w[i:i + 400], "Widgets: the board is on Prefs.deskScreen, and its SurfaceKeeper is still there")
st = src["Station.qml"]; i = st.find("id: mapWin")
ok(i > 0 and "screen: Prefs.deskScreen" in st[i:i + 300] and "SurfaceKeeper { id: mapKeep; window: mapWin }" in st[i:i + 500] and 'indexOf("HDMI")' not in st,
   "Station: the map is on Prefs.deskScreen (was its own \"first non-HDMI\" loop), SurfaceKeeper still there")
ok("readonly property var screen0: Prefs.deskScreen" in src["SetRoomHero.qml"], "SetRoomHero: the room hero reads Prefs.deskScreen")
ok("readonly property var _deskScr: Prefs.deskScreen" in theme and "readonly property real dpr: dprFor(_deskScr)" in theme
   and re.search(r"readonly property real fontDpi: \(_deskScr && _deskScr\.logicalPixelDensity > 0\)\s*\? _deskScr\.logicalPixelDensity \* 25\.4 : 96", theme) is not None,
   "Theme: dpr and fontDpi are the desktop screen's (were the first screen's)")

# ---------------------------------------------------------------- 4. the per-window grid
def fn(text, name, args):
    """The source of `function name(args) { ... }` as written in the QML (one line, or up to its closing brace at 4 spaces)."""
    head = "function %s(%s) {" % (name, args); a = text.find(head)
    if a < 0: return ""
    eol = text.find("\n", a); line = text[a:eol]
    if line.rstrip().endswith("}") and line.count("{") == line.count("}"): return line.strip()
    b = text.find("\n    }", a)
    return text[a:b + 6] if b > 0 else ""
F = {n: fn(theme, n, a) for n, a in (("dprFor", "scr"), ("hairFor", "scr"), ("pxFor", "v, scr"), ("screenScale", "scr"))}
P = {n: fn(prefs, n, a) for n, a in (("_cleanName", "v"), ("_tvByRule", "n"), ("isTvName", "name"))}
ok(all(F.values()), "Theme: dprFor, hairFor, pxFor and screenScale are there")
ok("Number.isFinite(r) && r > 0" in F["dprFor"], "Theme.dprFor: a ratio has to be a finite number above 0")
ok("readonly property real hair: 1 / dpr" in theme and "function px(v) { return Math.round(v * dpr) / dpr; }" in theme,
   "Theme: hair and px() are as they were (the desktop screen's grid)")
spec = (qs / "BarSpectrum.qml").read_text(encoding="utf-8")
ok("_screenW / 1920" in spec and "_screenH / 1200" in spec and "Math.max(0.80, Math.min(1.35," in spec
   and "Math.max(0.80, Math.min(1.35, Math.min(s.width / 1920, s.height / 1200)))" in F["screenScale"],
   "Theme.screenScale is BarSpectrum's own rule (1920x1200, 0.80..1.35), by name")
ok(all(F.values()) and all(re.search(r"\bScreen\.", v) is None for v in list(F.values()) + list(P.values())) and re.search(r"\bScreen\.", ds) is None,
   "no `Screen.` attachment in the helpers (settings-freeze-1212): a window passes its own screen in")

# ---------------------------------------------------------------- 5. the functions themselves, run
JS = r"""
function tv(o) {                       // Prefs.isTvName, as written, over a stand-in `prefs`
    const prefs = { arcadeMode: !!o.legacy, floorEnabled: !!o.legacy, _settingsRead: o.read !== false };
    const Quickshell = { screens: (o.names || []).filter(n => n !== "").map(n => ({ name: n })) };     // every name asked about is plugged in
    %(_cleanName)s
    %(_tvByRule)s
    prefs._tvByRule = _tvByRule;
    %(isTvName)s
    prefs.tvScreen = _cleanName(o.raw);
    return { tvScreen: prefs.tvScreen, ans: (o.names || []).map(n => isTvName(n)) };
}
function grid(desk) {                  // Theme's four helpers, as written, over a stand-in desktop screen
    const _deskScr = desk; let dpr = 1.0;
    %(dprFor)s
    %(hairFor)s
    %(pxFor)s
    %(screenScale)s
    dpr = dprFor(_deskScr);
    return { dpr, dprFor, hairFor, pxFor, screenScale };
}
const N = ["eDP-1", "HDMI-A-1", "DP-2", ""];
const r3 = x => Math.round(x * 1000) / 1000;
const out = { tv: {}, grid: {} };
const cases = { shipped: {}, legacy: { legacy: true }, named: { raw: "DP-2", legacy: true }, spaced: { raw: " HDMI-A-1 " }, blank: { raw: "   ", legacy: true },
                none: { raw: "none", legacy: true }, NONE: { raw: " NONE ", legacy: true }, number: { raw: 5, legacy: true }, nul: { raw: null }, undef: {},
                object: { raw: {}, legacy: true }, unread: { read: false, raw: "DP-2" }, unreadLegacy: { read: false, legacy: true } };
for (const k in cases) out.tv[k] = tv(Object.assign({ names: N }, cases[k]));
const g = grid({ devicePixelRatio: 1.25, width: 1536, height: 864 });
const ratios = { "null": null, "undefined": undefined, "zero": { devicePixelRatio: 0 }, "nan": { devicePixelRatio: NaN }, "inf": { devicePixelRatio: Infinity },
                 "neg": { devicePixelRatio: -2 }, "text": { devicePixelRatio: "2" }, "r1": { devicePixelRatio: 1.0 }, "r125": { devicePixelRatio: 1.25 },
                 "r15": { devicePixelRatio: 1.5 }, "r2": { devicePixelRatio: 2.0 } };
out.grid.deskDpr = g.dpr;
for (const k in ratios) out.grid[k] = [g.dprFor(ratios[k]), r3(g.hairFor(ratios[k])), r3(g.pxFor(10.3, ratios[k]))];
out.grid.noDesk = [grid(null).dpr, grid(null).dprFor(null), grid(undefined).dprFor({ devicePixelRatio: 2 }), grid({ devicePixelRatio: NaN }).dpr, grid({}).dpr];
const sz = (w, h) => r3(g.screenScale({ width: w, height: h }));
out.grid.scale = [sz(1366, 768), sz(1920, 1080), sz(1920, 1200), sz(3840, 2160), sz(2560, 1440), sz(0, 0), sz(NaN, 1080), r3(g.screenScale(null)),
                  r3(grid(null).screenScale(null)), r3(grid({ devicePixelRatio: 1, width: 1920, height: 1200 }).screenScale(undefined))];
console.log(JSON.stringify(out, (k, v) => (typeof v === "number" && !Number.isFinite(v)) ? String(v) : v));
"""
node = shutil.which("node")
if not (all(F.values()) and all(P.values())):
    ok(False, "the six functions could not be taken out of the QML to run them")
elif not node:
    note("node not found: the real-execution checks (the TV answer over 13 settings, the grid over 11 ratios and 10 sizes) did NOT run")
else:
    run = subprocess.run([node, "-e", JS % {**F, **P}], capture_output=True, text=True, timeout=30)
    if run.returncode != 0:
        ok(False, "node could not run the functions as written: " + run.stderr.strip().split("\n")[-1][:200])
    else:
        o = json.loads(run.stdout); tv, g = o["tv"], o["grid"]
        A = lambda k: tv[k]["ans"]                      # answers for eDP-1, HDMI-A-1, DP-2, ""
        ok(A("shipped") == [False, False, False, False] and A("undef") == A("shipped") and A("nul") == A("shipped"),
           "run: as shipped, the laptop panel, an HDMI monitor and a DisplayPort monitor are all desktop screens")
        ok(A("legacy") == [False] * 4, "run: an old floor_enabled / arcade value with nothing named: no screen is a TV, so an HDMI monitor keeps its taskbar")
        ok(A("named") == [False, False, True, False] and tv["named"]["tvScreen"] == "DP-2",
           "run: a named TV is that output and only that one, with an HDMI monitor beside it")
        ok(tv["spaced"]["tvScreen"] == "HDMI-A-1" and A("spaced") == [False, True, False, False], "run: \" HDMI-A-1 \" (spaces round it) names HDMI-A-1")
        ok(tv["blank"]["tvScreen"] == "" and A("blank") == A("shipped"), "run: \"   \" names nothing (no TV, as with no name)")
        ok(A("none") == [False] * 4 and A("NONE") == [False] * 4 and tv["NONE"]["tvScreen"] == "NONE",
           "run: \"none\" and \" NONE \" say no screen is a TV")
        ok(tv["number"]["tvScreen"] == "" and tv["object"]["tvScreen"] == "" and A("number") == A("shipped") and A("object") == A("shipped"),
           "run: _cleanName gives no name for a value that is not text (in the shell the adapter makes 7 into \"7\" first: an output nobody has, so no TV)")
        ok(A("unread") == [False, True, False, False] and A("unreadLegacy") == [False, True, False, False],
           "run: before settings are read an HDMI* output waits (as it always did) and nothing else does, whatever is stored")
        ok(g["deskDpr"] == 1.25 and all(g[k][0] == 1.25 for k in ("null", "undefined", "zero", "nan", "inf", "neg", "text")),
           "run: dprFor with no screen, no ratio, 0, NaN, Infinity, a negative or a text ratio is the desktop screen's ratio (1.25 here)")
        ok([g[k][0] for k in ("r1", "r125", "r15", "r2")] == [1, 1.25, 1.5, 2], "run: dprFor(1.0 / 1.25 / 1.5 / 2.0) is that screen's own ratio")
        ok([g[k][1] for k in ("r1", "r125", "r15", "r2", "nan")] == [1, 0.8, 0.667, 0.5, 0.8], "run: hairFor is one device pixel: 1, 0.8, 0.667, 0.5 (0.8 for a bad ratio on a 1.25 desk)")
        ok([g[k][2] for k in ("r1", "r125", "r15", "r2", "inf")] == [10, 10.4, 10, 10.5, 10.4], "run: pxFor(10.3) snaps to whole device pixels: 10, 10.4, 10, 10.5")
        ok(g["noDesk"] == [1, 1, 2, 1, 1], "run: with no desktop screen (or one with no ratio) the grid is 1.0, and a window's own ratio still counts")
        ok(g["scale"] == [0.8, 0.9, 1, 1.35, 1.2, 1, 1, 0.8, 1, 1],
           "run: screenScale 1366x768 0.80, 1080p 0.90, 1920x1200 1.00, 4K 1x 1.35, 1440p 1.20; no size or no screen -> 1.0 or the desktop's (got %s)" % g["scale"])

print("test_p1t5_multimon: %s" % ("PASS" if not bad else "FAIL (%d)" % bad))
sys.exit(1 if bad else 0)
