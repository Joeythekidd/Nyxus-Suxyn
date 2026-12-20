#!/usr/bin/env python3
"""P1-T3: visual-gate debt, and three small things the owner approved. Holds:

  1. The sky's rounded corner is SMOOTH: the round build of shaders/headliner.frag multiplies by the mask's own alpha
     (no hard step). The compiled round shader is dumped and read when qsb is on the machine; the plain one has no mask.
  2. tests/qs-loadtest.sh writes no bytecode into the tree under test and cannot reach this machine's system bus.
  3. Settings > Display has "This screen is a TV": it stores `tv_screen` (an output name, or "none"), shows what is true
     now, never offers the laptop's own panel, keeps an unplugged named screen in the list, and on a one-screen machine
     is only there to undo a choice. The row's own code is taken out of the page and RUN over cases (node).
     It is in the Settings search index and has Spanish and French.
  4. The voyage sky (Starlight3D) and its pause take Sys.ambientSaving, like the other ambient surfaces.
  5. The ratchet baselines were lowered to the tree (the stale entries are gone; no recorded total is above what ship
     had, nor above what this ticket left). The three gates are RUN; a count that later falls below its baseline is a NOTE.
  6. Twelve hand-set transition times are on the Theme's motion tokens (so Reduce motion reaches them); the countdown's
     real-time second is not. Rooms marks a carried window in the look's "this one" light, not the old warm token.
  7. A SetChoice menu is as tall as its rows (a two-line option is 42, not 34).

Reads repo files; runs the gate scripts, and node and qsb if they are there (NOTE, not PASS, when they are not)."""
import json, os, pathlib, re, shutil, subprocess, sys

repo = pathlib.Path(__file__).resolve().parent.parent
qs = repo / "quickshell"
bad = 0
def ok(c, m):
    global bad
    print(("PASS " if c else "FAIL ") + m); bad += 0 if c else 1
def note(m): print("NOTE " + m)
def raw(name): return (qs / name).read_text(encoding="utf-8")
def code(name):
    t = re.sub(r"/\*.*?\*/", "", raw(name), flags=re.S)
    return "\n".join(re.sub(r"(?<![:\"'])//.*$", "", l).rstrip() for l in t.split("\n"))
def block(src, head):
    """the {...} that follows `head`, braces matched ("" when `head` is not there)"""
    if head not in src: return ""
    i = src.index(head) + len(head); d, j = 1, i
    while d:
        d += {"{": 1, "}": -1}.get(src[j], 0); j += 1
    return src[i:j - 1]

# ---------------------------------------------------------------- 1. the smooth corner
frag = code("shaders/headliner.frag")
cuts = re.findall(r"#ifdef NYX_ROUND_MASK\n(.*?)#endif", frag, re.S)
ok(len(cuts) == 3 and cuts[2].strip() == "fragColor *= texture(mask, (qt_TexCoord0 - uMask.xy) * uMask.zw).a;",
   "headliner.frag: the round build's cut is one line, the mask's own alpha times the (premultiplied) colour")
ok("step(" not in cuts[2] and "smoothstep(" not in cuts[2], "headliner.frag: no step in the cut (a step is the stair-stepped corner)")
QSB = shutil.which("qsb") or ("/usr/lib/qt6/bin/qsb" if os.path.exists("/usr/lib/qt6/bin/qsb") else None)
if QSB:
    dump = subprocess.run([QSB, "--dump", str(qs / "shaders/headliner.round.frag.qsb")], capture_output=True, text=True).stdout
    lines = [l.strip() for l in dump.split("\n") if "fragColor *=" in l and "mask" in l]
    ok(len(lines) >= 2 and all(re.fullmatch(r"fragColor \*= texture\(mask, .*\)\.w;", l) for l in lines) and "step(0.002" not in dump,
       "compiled headliner.round.frag.qsb: every target (%d) multiplies by the mask's alpha and none has the step" % len(lines))
    plain = subprocess.run([QSB, "--dump", str(qs / "shaders/headliner.frag.qsb")], capture_output=True, text=True).stdout
    ok(len(plain) > 2000 and "uMask" not in plain and "sampler2D mask" not in plain, "compiled headliner.frag.qsb (the plain build) has no mask at all")
else:
    note("qsb is not on this machine: the compiled shaders were not read")

# ---------------------------------------------------------------- 2. the load test keeps to itself
lt = (repo / "tests/qs-loadtest.sh").read_text(encoding="utf-8")
m = re.search(r"\n  env -i (.*?)timeout -k 5", lt, re.S)
envline = m.group(1) if m else ""
ok(" PYTHONDONTWRITEBYTECODE=1 " in envline, "qs-loadtest.sh: the shell under test runs with PYTHONDONTWRITEBYTECODE=1 (no __pycache__ left in the tree)")
bus = re.search(r"DBUS_SYSTEM_BUS_ADDRESS=unix:path=(\S+)", envline)
ok(bus is not None and not os.path.exists(bus.group(1)) and bus.group(1).startswith("/nonexistent/"),
   "qs-loadtest.sh: the system bus address points at nothing (the test cannot start a service on this machine)")
ok("DBUS_SESSION_BUS_ADDRESS" not in envline and envline.lstrip().startswith("LANG=") , "qs-loadtest.sh: still `env -i`, and no session bus is handed in")
ok(subprocess.run(["bash", "-n", str(repo / "tests/qs-loadtest.sh")]).returncode == 0, "qs-loadtest.sh parses")

# ---------------------------------------------------------------- 3. This screen is a TV
disp, disp_raw = code("SetPageDisplay.qml"), raw("SetPageDisplay.qml")
row = block(disp, "SetRow {\n            id: tvRow")
ok('title: qsTr("This screen is a TV")' in row and 'sub: qsTr("The taskbar and widgets stay off the screen you choose")' in row, "Display: the row says what it does, in words")
ok(re.search(r'onChosen: function \(v\) \{ SettingsStore\.setValue\("tv_screen", String\(v\)\); \}', row) is not None
   and row.count("SettingsStore.setValue") == 1, "Display: a choice is stored as `tv_screen` through SettingsStore, and nothing else is written")
ok("value: tvRow.current" in row and "options: tvRow.options" in row and "segmentLimit: 0" in row, "Display: a menu, showing the row's own `current` and `options`")
ok("visible: tvRow.wanted" in row and re.search(r"visible: !Theme\.mxBleed \|\| page\.monitors\.length > 1 \|\| tvRow\.wanted", disp) is not None,
   "Display: the row, and the card round it, are shown when the row is wanted")
prefs = code("Prefs.qml")
ok('readonly property string tvScreen: prefs._cleanName(prefs._stored.tv_screen)' in prefs and 'property string tv_screen: ""' in prefs
   and "it has no Settings row yet" not in raw("Prefs.qml"), "Prefs: `tv_screen` is read as before (this ticket adds the row, not a second reader)")
NODE = shutil.which("node")
wanted = re.search(r"readonly property bool wanted: (.*)", row)
if not (wanted and "readonly property string current: {" in row and "readonly property var options: {" in row):
    ok(False, "run: the row has no `current` / `options` / `wanted` to run")
elif NODE:
    js = """
const cur = function (page, Prefs, tvRow) { %s };
const opt = function (page, Prefs, tvRow, qsTr) { %s };
const want = function (page, tvRow) { return %s; };
function prefsFor(stored) {                  // Prefs.isTvName, as Prefs.qml has it (settings read)
  const tv = typeof stored === "string" ? stored.trim() : "";
  return { tvScreen: tv, isTvName: function (n) { n = String(n || ""); if (n === "") return false;
           return tv !== "" && tv.toLowerCase() !== "none" && n === tv; } };
}
function run(names, stored) {
  const page = { monitors: names.map(function (n) { return { name: n }; }), niceName: function (m) { return m.name === "eDP-1" ? "Built-in display" : "Maker " + m.name; } };
  const Prefs = prefsFor(stored);
  const tvRow = { named: Prefs.tvScreen.toLowerCase() === "none" ? "" : Prefs.tvScreen, unplugged: "Not connected" };
  tvRow.current = cur(page, Prefs, tvRow);
  const o = opt(page, Prefs, tvRow, function (s) { return s; });
  return { current: tvRow.current, values: o.map(function (x) { return x.value; }), subs: o.map(function (x) { return x.sub || ""; }), wanted: want(page, tvRow) };
}
const three = ["eDP-1", "HDMI-A-1", "DP-2"];
console.log(JSON.stringify({
  fresh: run(three, ""), hdmi: run(three, "HDMI-A-1"), named: run(three, "DP-2"), none: run(three, " None "),
  gone: run(three, "DP-5"), panelNamed: run(three, "eDP-1"), one: run(["eDP-1"], ""), oneTv: run(["HDMI-A-1"], "HDMI-A-1"),
  oneTvNone: run(["HDMI-A-1"], "none"), nothing: run([], ""), notText: run(three, 7) }));
""" % (block(row, "readonly property string current: {"), block(row, "readonly property var options: {"),
       wanted.group(1))
    r = subprocess.run([NODE, "-e", js], capture_output=True, text=True)
    if r.returncode != 0:
        ok(False, "run: the row's code did not run: " + r.stderr.strip()[:300])
    else:
        o = json.loads(r.stdout)
        ok(o["fresh"]["current"] == "none" and o["fresh"]["values"] == ["none", "HDMI-A-1", "DP-2"] and o["fresh"]["wanted"],
           "run: fresh install, three screens: shows None; offers None and the two outside screens, never the laptop's own panel")
        ok(o["hdmi"]["current"] == "HDMI-A-1" and o["none"]["current"] == "none" and o["named"]["current"] == "DP-2",
           "run: shows what is TRUE now: the HDMI screen when it is named, None once \"none\" is stored, a named screen when one is named")
        ok(o["gone"]["current"] == "DP-5" and o["gone"]["values"] == ["none", "HDMI-A-1", "DP-2", "DP-5"] and o["gone"]["subs"][3] == "Not connected",
           "run: a named screen that is unplugged stays in the list, marked, and is what the row shows")
        ok(o["panelNamed"]["values"] == ["none", "eDP-1", "HDMI-A-1", "DP-2"] and o["panelNamed"]["current"] == "eDP-1",
           "run: a laptop panel somebody named by hand is still shown (so it can be undone)")
        ok(not o["one"]["wanted"] and not o["nothing"]["wanted"] and o["oneTv"]["wanted"] and o["oneTv"]["current"] == "HDMI-A-1" and not o["oneTvNone"]["wanted"],
           "run: with one screen the row is hidden, unless that screen IS the television (then it is there to undo it); no screens, no row")
        ok(o["notText"]["current"] == "none", "run: a stored value that is not text is no name")
        ok(all(v["values"][0] == "none" and len(set(v["values"])) == len(v["values"]) for v in o.values()), "run: None is always first and no screen is listed twice (11 cases)")
else:
    note("node is not on this machine: the row's code was not run")
idx = raw("SettingsIndex.qml")
ok(re.search(r'\{ key: "display", kind: "control",\s*label: qsTranslate\("SetPageDisplay", "This screen is a TV"\),\s*sub: qsTranslate\("SetPageDisplay", "The taskbar and widgets stay off the screen you choose"\) \}', idx) is not None,
   "Settings search finds the row (SettingsIndex.qml)")
for lang in ("es", "fr"):
    tsv = dict(l.rstrip("\n").split("\t", 1) for l in (qs / "i18n" / (lang + ".tsv")).read_text(encoding="utf-8").split("\n") if "\t" in l)
    ok(all(tsv.get(s, "") not in ("", s) for s in ("This screen is a TV", "The taskbar and widgets stay off the screen you choose", "Not connected", "None")),
       "i18n %s: the row's four strings are translated" % lang)

# ---------------------------------------------------------------- 4. the voyage sky follows the power-saver
s3d, shell = code("Starlight3D.qml"), code("shell.qml")
ok("readonly property bool saving: Sys.ambientSaving" in s3d and "readonly property int targetFps: root.saving ? root.fpsBattery : root.fpsAC" in s3d
   and "readonly property real quality: root.saving ? 0.5 : 1.0" in s3d, "Starlight3D: frame rate and march quality step down on Sys.ambientSaving")
ok("batteryCharging" not in s3d and "hasBattery" not in s3d and "onBattery" not in s3d, "Starlight3D: no battery reading of its own is left")
voy = block(shell, "Starlight3D {")
ok(re.search(r'skyEnabled: !\(SettingsStore\.boolValue\("voyage_battery_pause", true\)\s*&& Sys\.ambientSaving\)', voy) is not None and "batteryCharging" not in voy,
   "shell.qml: the voyage sky's pause is Sys.ambientSaving too (unplugged, or the power-saver profile on mains)")
ok(re.search(r"readonly property bool ambientSaving:", code("Sys.qml")) is not None, "Sys.ambientSaving exists")

# ---------------------------------------------------------------- 5. the ratchets, lowered
SHIP = {"one-surface": {"glass": 119, "kept-pool": 35, "dark-fill": 65, "warm-hex": 99, "old-ink": 44},
        "scale": {"gap": 87, "type": 63, "time": 30}, "corners": {"shadow": 5, "bloom": 8, "raised": 1, "clip": 12, "radius": 0}}
WANT = {"one-surface": {"glass": 115, "kept-pool": 35, "dark-fill": 59, "warm-hex": 98, "old-ink": 42},
        "scale": {"gap": 74, "type": 59, "time": 8}, "corners": {"shadow": 5, "bloom": 8, "raised": 0, "clip": 11, "radius": 0}}
env = dict(os.environ, PYTHONDONTWRITEBYTECODE="1")
for gate in ("one-surface", "scale", "corners"):
    base = json.loads((qs / "scripts" / (gate + "-baseline.json")).read_text(encoding="utf-8"))
    tot, files = base["_totals"], base["files"]
    summed = {k: sum(f.get(k, 0) for f in files.values()) for k in tot}
    ok(summed == tot and all(v > 0 for f in files.values() for v in f.values()), "%s baseline: the totals are the sum of the files, and no file is recorded at zero" % gate)
    ok(all(tot[k] <= SHIP[gate][k] for k in SHIP[gate]) and all(tot[k] <= WANT[gate][k] for k in WANT[gate]),
       "%s baseline: no total above ship's, and none above this ticket's (%s)" % (gate, ", ".join("%s %d" % (k, tot[k]) for k in sorted(tot))))
    r = subprocess.run([sys.executable, str(qs / "scripts" / ("check-%s.py" % gate))], capture_output=True, text=True, env=env, cwd=str(qs))
    pairs = re.findall(r"(\S+) (\d+) \(baseline (\d+)\)", r.stdout)
    ok(r.returncode == 0 and len(pairs) == len(tot) and all(int(a) <= int(b) for _n, a, b in pairs),
       "check-%s.py RUN: passes, no count in the tree above its baseline" % gate)
    loose = ["%s %s<%s" % p3 for p3 in pairs if int(p3[1]) < int(p3[2])]
    if loose: note("check-%s.py: counts now BELOW the baseline (%s): lower the baseline with --update-baseline" % (gate, ", ".join(loose)))
one, scale = (json.loads((qs / "scripts" / f).read_text(encoding="utf-8"))["files"] for f in ("one-surface-baseline.json", "scale-baseline.json"))
ok(not any(f in scale for f in ("CardDetailModal.qml", "Cards.qml", "FrostedGlassCard.qml", "mimir.qml", "DeepShadow.qml")) and "WinBars.qml" not in one
   and "glass" not in one.get("WinBars.qml", {}) and "mimir.qml" not in one, "the stale entries are gone: CardDetailModal, Cards, FrostedGlassCard, DeepShadow, mimir, and WinBars' four glass hits")

# ---------------------------------------------------------------- 6. times on the scale; the carried window's light
TOK = {"MediaNow.qml": ("durBase", 2), "MediaViz.qml": ("durRise", 2), "SnapPreview.qml": ("durOpen", 4), "StarTrack.qml": ("durQuick", 1),
       "Welcome.qml": ("durQuick", 1), "files/FiProgress.qml": ("durQuick", 1), "storekit/StoreDetail.qml": ("durOpen", 1)}
theme = raw("Theme.qml")
n = 0
for f, (tok, want) in TOK.items():
    beh = [l for l in code(f).split("\n") if "Behavior on" in l and "duration:" in l]
    got = sum(l.count("duration: Theme." + tok) for l in beh)
    n += got
    ok(got >= want and not any(re.search(r"duration: \d", l) for l in beh), "%s: its state transitions take Theme.%s (%d), none a number" % (f, tok, got))
ok(n >= 12 and all(re.search(r"readonly property int %s:\s+motionMs\(" % t, theme) for t in ("durBase", "durRise", "durOpen", "durQuick")),
   "twelve transitions, and each token they take goes through Theme.motionMs (Reduce motion reaches them)")
ok("Behavior on frac { NumberAnimation { duration: 900; easing.type: Easing.Linear } }" in code("ShotCountdownCard.qml"),
   "ShotCountdownCard: the countdown's sweep stays a real 900 ms (a clock, not a transition: Reduce motion must not shorten a second)")
rooms = code("Rooms.qml")
mc = block(rooms, "function markCarried(addr, on) {")
ok('var col = String(Theme.tealInk).replace("#", "");' in mc and "tealGlow" not in mc and rooms.count("Theme.tealGlow") == 1 and "if (Theme.mxBleed) return Theme.mbW;" in block(rooms, "function tint(name) {"),
   "Rooms: a carried window's border is Theme.tealInk (the look's \"this one\"); the old warm token is left in one place only, the kept looks' fallback behind the look switch")
ok(re.search(r"readonly property color tealInk: mx && !highContrast \? mxL : keepTealInk", theme) is not None
   and re.search(r'readonly property color mxL:\s+mxBleed \? "#FFFFFF"', theme) is not None,
   "Theme (read only): tealInk is the opaque light of the look (white on the black glass), so the hex handed to the compositor has six digits")

# ---------------------------------------------------------------- 7. a menu as tall as its rows
ch = code("SetChoice.qml")
ok(re.search(r'for \(var k = 0; k < choice\._opts\.length; k\+\+\) rows \+= choice\._opts\[k\]\.sub === "" \? 34 : 42;\s*var wanted = Math\.min\(280, rows \+ 8\);', ch) is not None
   and "choice._opts.length * 34 + 8" not in ch, "SetChoice: the menu's height is summed from its rows (34 a one-line row as before, 42 a two-line row)")
ok('height: modelData.sub === "" ? 30 : 42' in ch, "SetChoice: and 42 is what a two-line row is drawn at")

print("test_p1t3_gate_debt: %s" % ("PASS" if not bad else "FAIL (%d)" % bad))
sys.exit(1 if bad else 0)
