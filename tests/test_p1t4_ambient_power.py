#!/usr/bin/env python3
"""P1-T4: the ambient surfaces rest when asked to save power, and a rounded sky costs no live layer. Holds five things:

  1. Sys.qml tells the power profile in force (powerProfile, isPowerSaver) from Quickshell's PowerProfiles object:
     an event, never a poll or a process. Sys.ambientSaving is the one rule: unplugged, or power-saver chosen.
  2. Swirl, HeadlinerSky and Starlight all read that rule for `_saving`. HeadlinerSky's tier is Swirl's sum
     (the saving step + Sys.swirlGpuStep). REAL EXECUTION (node): the expressions are taken out of the QML as written
     and run over profile x power source x GPU class x opt-out. On mains or a desktop, with balanced or performance,
     every answer is the answer the old rule gave.
  3. Starlight's 25 fps clock runs only while the window is exposed, not covered by the focused window, not saving and
     not under Reduce motion; the beat follows the same rests. Its cover test is run (node) over fullscreen, another
     monitor, a window the size of the screen, a small window, no window.
  4. G4: HeadlinerSky can cut a host's rounded corners in the shader (cornerMask / maskPart ->
     shaders/headliner.round.frag.qsb), SkyBehind uses that for the Headliner sky and so drops its live layer there.
     The plain shader has no mask in it; with qsb on the machine, both compiled shaders are rebuilt and compared.
  5. Swirl's pressure chain looks again as its links arrive (a chain built inside a page that loads asynchronously was
     left unwired).

Reads repo files; runs node and qsb if they are there (NOTE, not PASS, when they are not). No shell, no display."""
import json, pathlib, re, shutil, subprocess, sys, tempfile

repo = pathlib.Path(__file__).resolve().parent.parent
qs = repo / "quickshell"
bad = 0
def ok(c, m):
    global bad
    print(("PASS " if c else "FAIL ") + m); bad += 0 if c else 1
def note(m): print("NOTE " + m)
def code(name):
    """A QML / GLSL file with its // and /* */ comments taken out."""
    t = (qs / name).read_text(encoding="utf-8")
    t = re.sub(r"/\*.*?\*/", "", t, flags=re.S)
    return "\n".join(re.sub(r"(?<![:\"'])//.*$", "", l).rstrip() for l in t.split("\n"))
src = {n: code(n) for n in ("Sys.qml", "Swirl.qml", "HeadlinerSky.qml", "Starlight.qml", "SkyBehind.qml", "Headliner.qml", "shaders/headliner.frag")}
def expr(text, name):
    """The right-hand side of `property <type> name: ...` as written: a { block } (returned as a called function), or an
    expression with its continuation lines (those that start with an operator)."""
    m = re.search(r"property \w+ %s:[ \t]*" % re.escape(name), text)
    if not m: return ""
    i = m.end()
    if text[i] == "{":
        d = 0
        for j in range(i, len(text)):
            d += (text[j] == "{") - (text[j] == "}")
            if d == 0: return "(function () %s)()" % text[i:j + 1]
        return ""
    lines = text[i:].split("\n"); out = [lines[0]]
    for l in lines[1:]:
        if l.strip().startswith(("&&", "||", "?", ":", "+")): out.append(l.strip())
        else: break
    return " ".join(out).strip()
def func(text, name):
    m = re.search(r"function %s\(([^)]*)\) \{" % re.escape(name), text)
    if not m: return ""
    d = 0
    for j in range(m.end() - 1, len(text)):
        d += (text[j] == "{") - (text[j] == "}")
        if d == 0: return text[m.start():j + 1]
    return ""
sysq, swirl, sky, star, behind, frag = (src[n] for n in ("Sys.qml", "Swirl.qml", "HeadlinerSky.qml", "Starlight.qml", "SkyBehind.qml", "shaders/headliner.frag"))

# ---------------------------------------------------------------- 1. Sys: the profile in force, by event
E = {"powerProfile": expr(sysq, "powerProfile"), "isPowerSaver": expr(sysq, "isPowerSaver"), "ambientSaving": expr(sysq, "ambientSaving")}
ok(all(E.values()), "Sys: powerProfile, isPowerSaver and ambientSaving are declared")
ok(all(re.search(r"readonly property \w+ %s:" % n, sysq) for n in E), "Sys: all three are read-only")
ok("PowerProfiles.profile" in E["powerProfile"] and "PowerProfile.PowerSaver" in E["powerProfile"] and "PowerProfile.Performance" in E["powerProfile"],
   "Sys.powerProfile follows Quickshell's PowerProfiles object (a D-Bus property: it changes when the profile does)")
ok(sysq.count('"powerprofilesctl", "get"') == 0 and "powerprofilesctl get" not in sysq,
   "Sys: no `powerprofilesctl get` is run to learn the profile (no process, no poll)")
ok(E["ambientSaving"] == "(sys.hasBattery && !sys.batteryCharging) || sys.isPowerSaver", "Sys.ambientSaving: unplugged, or the power-saver profile")

# ---------------------------------------------------------------- 2. the three surfaces read the one rule
C = {"swirl_saving": expr(swirl, "_saving"), "swirl_tier": expr(swirl, "_tier"), "sky_saving": expr(sky, "_saving"), "sky_tier": expr(sky, "_tier"),
     "sky_running": expr(sky, "running"), "star_saving": expr(star, "_saving"), "star_running": expr(star, "running")}
for who in ("swirl", "sky", "star"):
    ok(C[who + "_saving"] == "batterySaver && Sys.ambientSaving", "%s: `_saving` is batterySaver && Sys.ambientSaving (opt-out kept)" % {"swirl": "Swirl", "sky": "HeadlinerSky", "star": "Starlight"}[who])
ok("Sys.swirlGpuStep" in C["sky_tier"] and "Theme.swirlTierBatteryStepDown" in C["sky_tier"], "HeadlinerSky._tier: the saving step + Sys.swirlGpuStep, as Swirl.qml")
ok("readonly property bool _saving: skyItem._saving" in src["Headliner.qml"] and "batterySaver: root.batterySaver" in src["Headliner.qml"],
   "Headliner.qml: still forwards to HeadlinerSky (one definition)")
ok("alwaysAlive && !_saving" in swirl, "Swirl: `alwaysAlive` is still ignored while saving, and only then")

# ---------------------------------------------------------------- 3. Starlight's clock
ok(C["star_running"] == "root.visible && root.windowExposed && !root.coveredByViewport && !root._saving && !Prefs.reducedMotion",
   "Starlight.running: visible, exposed, not covered, not saving, not Reduce motion")
t = re.search(r"Timer \{\s*running: ([^\n]+)\s*repeat: true\s*interval: 40", star)
ok(t is not None and t.group(1).strip() == "root.running", "Starlight: the 40 ms clock runs on `root.running` and nothing else")
ok(re.search(r"beatLift: root\.windowExposed && !root\.coveredByViewport && !root\._saving && Beat\.hot", star) is not None,
   "Starlight: the beat rests when the sky is covered or saving (it redraws the shader at the music's frame rate)")
ok("readonly property bool coveredByViewport: root._coversViewport(root.topIpc)" in star and "Hyprland.refreshToplevels()" in star
   and re.search(r"Connections \{\s*target: Hyprland\s*enabled: root\.visible", star) is not None,
   "Starlight: cover is read from the focused window, refreshed on window events only while the sky is switched on")
ok(len(re.findall(r"\bTimer \{", star)) == 3 and "repeat: false" in star, "Starlight: no new repeating timer (the settle, the one-shot refresh, the twinkle clock)")
F = {"covers": func(star, "_coversViewport")}

# ---------------------------------------------------------------- 4. G4: the shader cuts the corners
ok("property var cornerMask: null" in sky and "property rect maskPart: Qt.rect(0, 0, 1, 1)" in sky, "HeadlinerSky: cornerMask (none by default) and maskPart (the whole item by default)")
ok(re.search(r'fragmentShader: Qt\.resolvedUrl\(sky\.cornerMask \? "shaders/headliner\.round\.frag\.qsb"\s*: "shaders/headliner\.frag\.qsb"\)', sky) is not None,
   "HeadlinerSky: the round shader only when a mask is given; otherwise the shader it always loaded")
ok("readonly property var mask: sky.cornerMask" in sky and "readonly property vector4d uMask:" in sky, "HeadlinerSky: hands the shader its `mask` and `uMask`")
ok("readonly property bool _skyCuts: root.radius > 0 && Prefs.skyWantsHeadliner" in behind
   and "layer.enabled: !root._skyCuts && root.radius > 0 && root.width > 2 && root.height > 2" in behind,
   "SkyBehind: no live layer round the Headliner sky; the layer stays for a still picture (wallpaper, layered)")
ok("cornerMask: root._skyCuts ? roundMask : null" in behind and re.search(r"maskPart: Qt\.rect\(root\.paneScreenX / root\.screenW, root\.paneScreenY / root\.screenH,\s*root\.width / root\.screenW, root\.height / root\.screenH\)", behind) is not None,
   "SkyBehind: gives the sky its own rounded mask and the piece of the screen the pane covers")
ok(re.search(r"Rectangle \{\s*visible: !root\._skyCuts\s*anchors\.fill: parent\s*color: \"black\"", behind) is not None,
   "SkyBehind: the square black floor is not drawn under a sky that cuts its own corners")
raw = (qs / "shaders/headliner.frag").read_text(encoding="utf-8")
marker = raw.find("PORTABLE BODY BELOW")
blocks = re.findall(r"#ifdef NYX_ROUND_MASK\n(.*?)#endif", raw, re.S)
ok(raw.count("PORTABLE BODY BELOW") == 1 and len(blocks) == 3 and raw.find("vec4 uMask;") < marker and raw.find("uniform sampler2D mask;") < marker
   and "fragColor *= texture(mask, (qt_TexCoord0 - uMask.xy) * uMask.zw).a;" in blocks[2] and "step(" not in re.sub(r"//.*", "", blocks[2]),
   "headliner.frag: the mask uniform and sampler are in the Qt header (above the portable-body marker); the cut is the last line of main() and is the mask's own alpha (a smooth corner edge, the owner's choice 12-18; no hard step), all under #ifdef NYX_ROUND_MASK")
plain = re.sub(r"#ifdef NYX_ROUND_MASK\n.*?#endif\n", "", raw, flags=re.S)
ok("mask" not in re.sub(r"//.*", "", plain) and "uMask" not in plain, "headliner.frag: without the macro, nothing of the mask is left in the source")
build = (qs / "shaders/build.sh").read_text(encoding="utf-8")
ok("grep -q '^#ifdef NYX_ROUND_MASK' \"$src\"" in build and '-D NYX_ROUND_MASK -o "${src%.frag}.round.frag.qsb"' in build, "shaders/build.sh builds <name>.round.frag.qsb for a shader that carries the macro")
plain_qsb, round_qsb = qs / "shaders/headliner.frag.qsb", qs / "shaders/headliner.round.frag.qsb"
ok(plain_qsb.is_file() and round_qsb.is_file() and round_qsb.stat().st_size > 1000, "both compiled shaders are in the tree")
qsb = next((c for c in ("/usr/lib/qt6/bin/qsb", shutil.which("qsb6") or "", shutil.which("qsb") or "") if c and pathlib.Path(c).exists()), None)
if not (plain_qsb.is_file() and round_qsb.is_file()):
    pass                                                    # already a FAIL on the line above
elif not qsb:
    note("qsb not found: the compiled shaders were NOT inspected or rebuilt")
else:
    dump = lambda p: subprocess.run([qsb, "--dump", str(p)], capture_output=True, text=True, timeout=60).stdout
    dr, dp = dump(round_qsb), dump(plain_qsb)
    ok("sampler2D mask" in dr and "uMask" in dr and "sampler2D mask" not in dp and "uMask" not in dp,
       "compiled: headliner.round.frag.qsb samples `mask` with `uMask`; headliner.frag.qsb (every other surface) has neither")
    ver = subprocess.run([qsb, "--version"], capture_output=True, text=True).stdout.strip()
    with tempfile.TemporaryDirectory() as td:
        a, b = pathlib.Path(td) / "p.qsb", pathlib.Path(td) / "r.qsb"
        subprocess.run([qsb, "--glsl", "300 es,330", "-o", str(a), str(qs / "shaders/headliner.frag")], capture_output=True, timeout=120)
        subprocess.run([qsb, "--glsl", "300 es,330", "-D", "NYX_ROUND_MASK", "-o", str(b), str(qs / "shaders/headliner.frag")], capture_output=True, timeout=120)
        same = a.is_file() and b.is_file() and a.read_bytes() == plain_qsb.read_bytes() and b.read_bytes() == round_qsb.read_bytes()
    if same or " 6.12" in ver:
        ok(same, "compiled: rebuilding headliner.frag gives the two .qsb files in the tree, byte for byte (%s)" % ver)
    else:
        note("rebuilt shaders differ from the tree under %s (they were built with qsb 6.12): not compared byte for byte" % ver)

# ---------------------------------------------------------------- 5. Swirl's chain looks again
ok("property int made: 0" in swirl and "onItemAdded: pChain.made++" in swirl
   and "readonly property Item _prev: pChain.made > 0 && link.index > 0 ? pChain.itemAt(link.index - 1) : null" in swirl
   and "property variant uPressure: _prev ? _prev.out : pClearBuf" in swirl,
   "Swirl: a pressure link finds the link ahead of it again as links arrive, and reads the cleared buffer until then (no `.out` of null)")
ok("readonly property var _pTail: pChain.made > 0 && pChain.count > 0 ? pChain.itemAt(pChain.count - 1) : null" in swirl, "Swirl: the chain's tail is looked up again too")

# ---------------------------------------------------------------- the expressions themselves, run
JS = r"""
const E = %s, C = %s;
%s
const ev = (e, scope) => (new Function("scope", "with (scope) { return (" + e + "); }"))(scope);
const PowerProfile = { PowerSaver: 0, Balanced: 1, Performance: 2 };
const Theme = { swirlTierOrder: ["full", "high", "lean", "floor"], swirlTierDefault: "full", swirlTierBatteryStepDown: 1, qualityCfg: { sky_hz: 25 } };
const rows = [];
for (const prof of ["Balanced", "Performance", "PowerSaver"]) for (const power of ["desktop", "mains", "battery"]) for (const gpu of [0, 1, 2]) for (const opt of [true, false]) {
    const sys = { hasBattery: power !== "desktop", batteryCharging: power === "mains" };
    sys.powerProfile = ev(E.powerProfile, { PowerProfiles: { profile: PowerProfile[prof] }, PowerProfile });
    sys.isPowerSaver = ev(E.isPowerSaver, { sys });
    sys.ambientSaving = ev(E.ambientSaving, { sys });
    sys.swirlGpuStep = gpu;
    const was = opt && sys.hasBattery && !sys.batteryCharging;                 // the rule before this change
    const base = { Sys: sys, Theme, Prefs: { reducedMotion: false }, batterySaver: opt, qualityTier: "auto" };
    const sw = Object.assign({}, base); sw._saving = ev(C.swirl_saving, sw); sw.tier = ev(C.swirl_tier, sw);
    const sk = Object.assign({ visible: true, active: true, twinkling: true, width: 800, height: 600 }, base); sk._saving = ev(C.sky_saving, sk); sk.tier = ev(C.sky_tier, sk);
    sk.running = ev(C.sky_running, sk);
    const root = { visible: true, windowExposed: true, coveredByViewport: false }; root._saving = ev(C.star_saving, base);
    const st = ev(C.star_running, { root, Prefs: base.Prefs });
    rows.push({ prof: sys.powerProfile, power, gpu, opt, was, swS: sw._saving, skS: sk._saving, stS: root._saving, swT: sw.tier, skT: sk.tier, skR: sk.running, stR: st });
}
const out = { rows, cover: {}, star: {} };
const cover = (o, mon, w, h) => { const root = { hlMonitor: mon, width: w, height: h }; return ev("(" + F_covers + ")(o)", { root, o }); };
const mon = { id: 3 };
out.cover = { none: cover(null, mon, 1920, 1080), noMonitor: cover({ monitor: 3, fullscreen: 1 }, null, 1920, 1080), fullscreen: cover({ monitor: 3, fullscreen: 2, at: [0, 0], size: [10, 10] }, mon, 1920, 1080),
              otherMonitor: cover({ monitor: 4, fullscreen: 1 }, mon, 1920, 1080), screenSized: cover({ monitor: 3, fullscreen: 0, at: [0, 0], size: [1920, 1080] }, mon, 1920, 1080),
              nearlyScreen: cover({ monitor: 3, fullscreen: 0, at: [6, 6], size: [1908, 1068] }, mon, 1920, 1080), tiled: cover({ monitor: 3, fullscreen: 0, at: [8, 48], size: [1904, 1024] }, mon, 1920, 1080),
              small: cover({ monitor: 3, fullscreen: 0, at: [200, 200], size: [800, 600] }, mon, 1920, 1080), noGeometry: cover({ monitor: 3, fullscreen: 0 }, mon, 1920, 1080),
              unsized: cover({ monitor: 3, fullscreen: 0, at: [0, 0], size: [1920, 1080] }, mon, 0, 0) };
const sr = (o) => ev(C.star_running, { root: Object.assign({ visible: true, windowExposed: true, coveredByViewport: false, _saving: false }, o.root || {}), Prefs: { reducedMotion: !!o.reduced } });
out.star = { plain: sr({}), hidden: sr({ root: { visible: false } }), unexposed: sr({ root: { windowExposed: false } }), covered: sr({ root: { coveredByViewport: true } }),
             saving: sr({ root: { _saving: true } }), reduced: sr({ reduced: true }) };
console.log(JSON.stringify(out));
"""
node = shutil.which("node")
if not (all(E.values()) and all(C.values()) and F["covers"]):
    ok(False, "the expressions could not be taken out of the QML to run them (missing: %s)" % [k for k, v in {**E, **C, **F}.items() if not v])
elif not node:
    note("node not found: the real-execution checks (54 power cases x 3 surfaces, 10 cover cases, 6 clock cases) did NOT run")
else:
    run = subprocess.run([node, "-e", JS % (json.dumps(E), json.dumps(C), "const F_covers = %s;" % json.dumps(F["covers"]))], capture_output=True, text=True, timeout=30)
    if run.returncode != 0:
        ok(False, "node could not run the expressions as written: " + run.stderr.strip().split("\n")[-1][:200])
    else:
        o = json.loads(run.stdout); R = o["rows"]
        order = ["full", "high", "lean", "floor"]
        want = lambda r: r["opt"] and (r["power"] == "battery" or r["prof"] == "power-saver")
        ok(len(R) == 54 and all(r["swS"] == r["skS"] == r["stS"] == want(r) for r in R),
           "run: all 54 cases, Swirl / HeadlinerSky / Starlight agree: saving when unplugged or in power-saver, never when opted out")
        calm = [r for r in R if r["prof"] != "power-saver"]
        ok(len(calm) == 36 and all(r["skS"] == r["was"] for r in calm),
           "run: on balanced and performance (36 cases) `_saving` is exactly what the old rule gave: nothing changes there")
        mains = [r for r in R if r["prof"] != "power-saver" and r["power"] != "battery" and r["gpu"] == 0]
        ok(len(mains) == 8 and all(not r["skS"] and r["skT"] == "full" and r["swT"] == "full" and r["skR"] and r["stR"] for r in mains),
           "run: mains or a desktop, balanced or performance, discrete GPU: not saving, full tier, sky and starlight running (the look as it was)")
        ps = [r for r in R if r["prof"] == "power-saver" and r["power"] != "battery" and r["opt"]]
        ok(len(ps) == 6 and all(r["skS"] and not r["was"] and not r["skR"] and not r["stR"] for r in ps),
           "run: power-saver on mains or a desktop: saving (the old rule said no), the sky's twinkle and the starlight clock stop")
        ok(all(r["skS"] and not r["skR"] and not r["stR"] for r in R if r["power"] == "battery" and r["opt"]), "run: on battery, any profile: saving, clocks stopped")
        ok(all(not r["skS"] and r["skR"] and r["stR"] for r in R if not r["opt"]), "run: batterySaver false opts a surface out in every case")
        ok(all(r["skT"] == r["swT"] == order[min(3, (1 if r["skS"] else 0) + r["gpu"])] for r in R),
           "run: HeadlinerSky's tier is Swirl's tier in every case (saving step + GPU step, clamped to the ladder)")
        c = o["cover"]
        ok(c["fullscreen"] and c["screenSized"] and c["nearlyScreen"], "run: covered by a fullscreen window, a window the size of the screen, or one within 6 px of it")
        ok(not any(c[k] for k in ("none", "noMonitor", "otherMonitor", "tiled", "small", "noGeometry", "unsized")),
           "run: not covered with no window, a window on another monitor, a tiled or small window, no geometry, or before the panel has a size")
        s = o["star"]
        ok(s == {"plain": True, "hidden": False, "unexposed": False, "covered": False, "saving": False, "reduced": False},
           "run: the starlight clock runs with the desktop in view and stops when hidden, not yet exposed, covered, saving or under Reduce motion")

print("test_p1t4_ambient_power: %s" % ("PASS" if not bad else "FAIL (%d)" % bad))
sys.exit(1 if bad else 0)
