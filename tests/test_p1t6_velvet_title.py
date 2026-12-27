#!/usr/bin/env python3
"""P1-T6: the desktop glass is velvet plum out of the box, and a window's title floats bare. Holds three things:

  1. shaders/plumkey.frag maps the glass ground onto one scale, black -> white without a jump. The scale is taken
     out of the source and RUN over 0..1. The compiled shader is rebuilt and compared when qsb is on the machine.
     T-0190 (2026-12-24, the owner: "no purple anywhere", "more black with little of the other two colors"): the
     scale was the VELVET one of 12-18, with blue above red at every stop, and that is the violet he now wants
     gone. It is the 2.0 look's plum and wine now: red at or above blue, the wine 112,24,72 where #7b2491 stood,
     and no stop brighter than the velvet stop it replaced. What this part holds was turned round to match: it
     used to demand blue above red and the six measured velvet stops, and it now demands the opposite.
  2. Headliner.qml: with nothing stored, `sky_glass` is off (T-0195: plain black); turned on it has lift 1.8 and plum 2.2, and it is the drawn glass
     (StartSlab, same values as before), not a picture. Theme.glassRichPlum is NOT changed here: the GTK sheets and
     the Python palette are tied to it (tests/test_p1t1_glass_palette.py).
  3. WinBars.qml draws no plate: no floor, glass, swell, edge, border or boxed button. Icon + title are one centred
     group that can never reach the controls' room (the width rule is RUN over strip and title sizes); the three
     controls are bare glyphs that show, and take clicks, only while the pointer is on the strip (or, for a finger,
     for 4 s after a tap on it). Drag, double-click,
     the menus, the input mask and the frame counter are as they were, and nothing in the file runs on its own.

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
    t = (qs / name).read_text(encoding="utf-8")
    t = re.sub(r"/\*.*?\*/", "", t, flags=re.S)
    return "\n".join(re.sub(r"(?<![:\"'])//.*$", "", l).rstrip() for l in t.split("\n"))

# ---------------------------------------------------------------- 1. the velvet scale
frag = code("shaders/plumkey.frag")
C = r"(?:vec3\((0\.0|1\.0)\)|hx\((\d+),\s*(\d+),\s*(\d+)\))"
segs = re.findall(r"(?:if|else if)\s*\(l < ([0-9.]+)\)\s*p = mix\(%s,\s*%s,\s*([^;]+)\);" % (C, C), frag)
last = re.search(r"else\s+p = mix\(%s,\s*%s,\s*([^;]+)\);" % (C, C), frag)
def col(g):
    return (float(g[0]) * 255,) * 3 if g[0] else tuple(float(x) for x in g[1:4])
stops = []                                                  # (position on the scale, (r, g, b)) in order
for s in segs:
    if not stops: stops.append((0.0, col(s[1:5])))
    stops.append((float(s[0]), col(s[5:9])))
if last: stops.append((1.0, col(last.groups()[4:8])))
ok(len(segs) == 9 and last is not None and len(stops) == 11, "plumkey.frag: the scale reads as 10 pieces between 11 stops (found %d + %s)" % (len(segs), "a last" if last else "no last"))
if len(stops) == 11:
    pos = [p for p, _ in stops]; rgb = [c for _, c in stops]
    ok(rgb[0] == (0, 0, 0) and rgb[-1] == (255, 255, 255), "the scale starts at black (the void between the stars stays black) and ends at pure white")
    ok(pos == sorted(pos) and len(set(pos)) == 11, "the stops' positions rise")
    want = {(15, 6, 13), (34, 10, 27), (70, 16, 46), (112, 24, 72)}
    ok(want <= set(rgb), "the 2.0 look's plum and wine are in it: #0f060d #220a1b #46102e and the wine #701848 (112,24,72)")
    velvet = {(25, 1, 31), (28, 1, 34), (33, 1, 39), (37, 7, 45), (76, 12, 92), (123, 36, 145), (190, 143, 204)}
    ok(not (velvet & set(rgb)), "none of the violet velvet stops is left in it")
    body = [(p, c) for p, c in stops[1:] if p < 0.6]
    ok(all(c[0] >= c[2] for _, c in stops), "every stop has red level with or ahead of blue (T-0190: no violet; the velvet scale had blue above red)")
    ok(all(c[1] < c[2] and c[1] <= 0.45 * max(c) for _, c in body), "every stop below the highlights has green under blue and under half of its strongest channel (plum and wine, not grey and not brown)")
    ok(all(max(c) / 255 <= p + 0.004 for p, c in stops) and all(max(c) / 255 >= 0.70 * p for p, c in stops[1:]),
       "no stop is brighter than its place on the scale, and none is under 0.7 of it: black leads, and each layer of the glass is still told from the next")
    ok(all(rgb[i + 1][k] >= rgb[i][k] for i in range(10) for k in range(3)), "no channel ever goes down along the scale (no band, no hue turning back)")
    # the mixing terms must hand over exactly at each stop
    terms = [s[9].strip() for s in segs] + [last.groups()[8].strip()]
    good = True
    for i, t in enumerate(terms):
        lo, hi = pos[i], pos[i + 1]
        m = re.fullmatch(r"(?:\(l - ([0-9.]+)\)|l) / ([0-9.]+)", t)
        good &= m is not None and abs(float(m.group(1) or 0) - lo) < 1e-9 and abs(float(m.group(2)) - (hi - lo)) < 1e-6
    ok(good, "each piece runs from its own stop to the next (offset and span match the stops): no jump where two pieces meet")
    # run it
    def at(l):
        for i in range(10):
            if l < pos[i + 1] or i == 9:
                t = (l - pos[i]) / (pos[i + 1] - pos[i]); return tuple(rgb[i][k] + (rgb[i + 1][k] - rgb[i][k]) * t for k in range(3))
    ys = [at(i / 2000) for i in range(2001)]
    ok(max(max(abs(ys[i + 1][k] - ys[i][k]) for k in range(3)) for i in range(2000)) < 1.0, "run: across 2001 points no step is as large as one level of colour")
    mid = [y for i, y in enumerate(ys) if 0.031 <= i / 2000 <= 0.569]          # from the first stop to the wine stop
    ok(all(y[0] >= y[2] for y in ys) and all(y[1] < y[2] and y[1] <= 0.45 * max(y) + 1e-9 for y in mid),
       "run: red is level with or ahead of blue at every point of the scale (no violet anywhere on it), and from the first stop up to the wine green stays under blue and under half of the strongest channel")
    ok(tuple(round(v) for v in at(0.1765)) == (34, 10, 27) and at(0.0) == (0, 0, 0), "run: black stays black; the glass's lit corner (0.1765 on the scale) is the plum #220a1b")
ok(re.search(r"l = pow\(clamp\(l, 0\.0, 1\.0\), 1\.0 / max\(lift, 0\.2\)\);", frag) is not None
   and "max(rgb.r, max(rgb.g, rgb.b)) * 0.6 + dot(rgb, vec3(0.2126, 0.7152, 0.0722)) * 0.4" in frag,
   "plumkey.frag: how brightness is read and the lift are as they were (only the scale's colours moved)")
# T-0099: the output line. It is still the plum times the alpha times the opacity with the alpha untouched, but the
# ground is a 16-bit layer now, so it leaves through a toe (black under half a level of the layer) and one 8-bit level
# of triangular noise at the write: the fade into black has no cliff and no bands. Both are taken out of the source
# and RUN.
toe = re.search(r"float toe = smoothstep\(([0-9.]+) / 255\.0, ([0-9.]+) / 255\.0, max\(c\.r, max\(c\.g, c\.b\)\)\);", frag)
ign = re.search(r"float ign\(vec2 p\) \{\s*return fract\(([0-9.]+) \* fract\(dot\(p, vec2\(([0-9.]+), ([0-9.]+)\)\)\)\);\s*\}", frag)
dth = re.search(r"vec3 ditherTri\(vec3 pm\) \{\s*float u = ign\(gl_FragCoord\.xy\) \* 2\.0 - 1\.0;\s*float t = sign\(u\) \* \(1\.0 - sqrt\(1\.0 - abs\(u\)\)\);\s*"
                r"return max\(pm \+ \(t / ([0-9.]+)\) \* min\(vec3\(1\.0\), min\(pm, 1\.0 - pm\) \* ([0-9.]+)\), 0\.0\);\s*\}", frag)
writes = [w.strip() for w in re.findall(r"fragColor\s*=\s*([^;]+);", frag)]
toe = toe if toe and float(toe.group(1)) < float(toe.group(2)) else None           # a toe with no width is a cliff: not a toe
ok(toe is not None and "vec4 o = vec4(p * (c.a * toe), c.a) * qt_Opacity;" in frag and writes == ["vec4(ditherTri(o.rgb), o.a)"],
   "plumkey.frag: the output is still the plum times the alpha times the opacity, alpha untouched; it passes a toe measured on what the layer stores and is dithered once, after the opacity, at the only write")
ok(ign is not None and dth is not None,
   "plumkey.frag: the dither is one triangular noise value for a screen pixel (nothing moving in it, the same on all three channels), never larger than the light it is added to or the room above it")
if toe and ign and dth:
    e0, e1 = float(toe.group(1)) / 255, float(toe.group(2)) / 255
    def toe_at(x):
        t = min(max((x - e0) / (e1 - e0), 0.0), 1.0); return t * t * (3 - 2 * t)
    ok(all(toe_at(k / 255) == (1.0 if k else 0.0) for k in range(256)),
       "run: on an 8-bit ground (0 or whole levels) the toe is exactly 0 or exactly 1, so the output is the line it always was: plum * alpha * opacity")
    tv = [toe_at(i / 255000) for i in range(2001)]                       # 0 .. 2 levels of the layer, 1/1000 of a level apart
    ok(all(v == 0.0 for v in tv[:501]) and all(v == 1.0 for v in tv[1000:]) and all(0.0 < v < 1.0 for v in tv[501:1000])
       and all(tv[i + 1] >= tv[i] for i in range(2000)) and max(tv[i + 1] - tv[i] for i in range(2000)) < 0.004,
       "run: under half a level of the layer the ground is exact black, from one whole level up it is the lift's own curve, and between the two it only rises, with no jump (the fade to black has no cliff)")
    amp, room = 1.0 / float(dth.group(1)), float(dth.group(2))
    def dither(pm, t): return max(pm + t * amp * min(1.0, min(pm, 1.0 - pm) * room), 0.0)
    tt = [i / 100 - 1 for i in range(201)]                               # the noise, -1 .. 1, symmetric about 0
    pms = [i / 2550 for i in range(2551)] + [i / 255000 for i in range(1001)]   # 0 .. 1 in tenths of a level, and the first level in thousandths
    ok(all(dither(0.0, t) == 0.0 and dither(1.0, t) == 1.0 for t in tt), "run: the dither leaves exact black exact black and full full, whatever the noise is")
    ok(all(0.0 <= dither(pm, t) <= 1.0 and abs(dither(pm, t) - pm) <= min(1 / 255, pm, 1 - pm) + 1e-12 for pm in pms for t in tt),
       "run: the dither never moves a value by more than one 8-bit level, nor by more than the light there or the room left above it")
    ok(all(abs(sum(dither(pm, t) - pm for t in tt)) < 1e-12 for pm in pms),
       "run: the dither adds as much as it takes away at every brightness (the plum scale, the lift and every layer's brightness are the numbers they were)")
    k, kx, ky = (float(g) for g in ign.groups())
    ns = []
    for y in range(256):
        for x in range(256):
            u = ((k * ((kx * (x + 0.5) + ky * (y + 0.5)) % 1.0)) % 1.0) * 2 - 1
            ns.append((1 if u > 0 else -1 if u < 0 else 0) * (1 - abs(1 - abs(u)) ** 0.5))
    mean, var = sum(ns) / len(ns), sum(n * n for n in ns) / len(ns)
    ok(max(abs(n) for n in ns) < 1.0 and abs(mean) < 0.005 and abs(var - 1 / 6) < 0.005,
       "run: over a 256 x 256 block of screen pixels the noise stays inside one level, averages %.4f (nothing added to the picture) and is spread as triangular noise is (variance %.4f, 1/6 = 0.1667)" % (mean, var))
qsb = next((c for c in ("/usr/lib/qt6/bin/qsb", shutil.which("qsb6") or "", shutil.which("qsb") or "") if c and pathlib.Path(c).exists()), None)
built = qs / "shaders/plumkey.frag.qsb"
if not built.is_file():
    ok(False, "shaders/plumkey.frag.qsb is in the tree")
elif not qsb:
    note("qsb not found: the compiled plum key was NOT rebuilt or compared with its source")
else:
    ver = subprocess.run([qsb, "--version"], capture_output=True, text=True).stdout.strip()
    with tempfile.TemporaryDirectory() as td:
        a = pathlib.Path(td) / "p.qsb"
        subprocess.run([qsb, "--glsl", "300 es,330", "-o", str(a), str(qs / "shaders/plumkey.frag")], capture_output=True, timeout=120)
        same = a.is_file() and a.read_bytes() == built.read_bytes()
    if same or " 6.12" in ver:
        ok(same, "compiled: rebuilding plumkey.frag (build.sh's flags) gives plumkey.frag.qsb byte for byte (%s)" % ver)
    else:
        note("the rebuilt plum key differs from the tree under %s (it was built with qsb 6.12): not compared byte for byte" % ver)

# ---------------------------------------------------------------- 2. the fresh-install default
hl = code("Headliner.qml")
ok('readonly property bool skyGlass: SettingsStore.boolValue("sky_glass", false)' in hl, "Headliner: with nothing stored, the star field is plain black and the layered glass ground is off (T-0195)")
ok('property real lift: SettingsStore.numberValue("sky_glass_lift", 1.8)' in hl and 'edgeBleed: SettingsStore.numberValue("sky_glass_plum", 2.2)' in hl,
   "Headliner: with nothing stored, lift is 1.8 and plum is 2.2 (the owner's own desk)")
ok('readonly property string skyGlassImage: SettingsStore.stringValue("sky_glass_image", "")' in hl and 'visible: root.skyGlassImage === ""' in hl,
   "Headliner: no picture by default: the glass is drawn (no file to be missing, sharp at any size)")
slab = re.search(r"StartSlab \{(.*?)\n            \}", hl, re.S)
ok(slab is not None and all(k in slab.group(1) for k in ("cornerRadius: Theme.r2; level: 1; seam: false", "floorOn: true; floorAlpha: 0.98; ground: Theme.elevated", "bloomAtRest: true")),
   "Headliner: the glass itself is the same slab with the same values (structure and depth untouched)")
ok('fragmentShader: Qt.resolvedUrl("shaders/plumkey.frag.qsb")' in hl and 'fragmentShader: Qt.resolvedUrl("shaders/starkey.frag.qsb")' in hl
   and re.search(r"twinkleDepth: 0\.45\s+density: 1\.65", hl) is not None and "master: 1.18" in hl, "Headliner: the stars over it are as they were (same key, depth 0.45, density 1.65, master 1.18)")
ok('readonly property color glassRichPlum: highContrast ? "#000000" : Qt.rgba(16.5/255, 4.4/255, 15.3/255, 1)' in code("Theme.qml"),
   "Theme.glassRichPlum is #11040F, the owner's pick of 12-12 (T-0181 took the 12-18 quarter lift back), and black under high contrast (T-0209)")

# ---------------------------------------------------------------- 3. the bare floating title
wb = code("WinBars.qml")
a, b = wb.find("Item {\n                        id: plate"), wb.find("Repeater {\n                        model: slot.live ? slot.b.cuts.length : 0")
plate = wb[a:b] if 0 < a < b else ""
ok(plate != "", "WinBars: the strip's block is where it was (before the cut-away pass)")
for gone, what in (("SeptCutRect", "floor, swell or border"), ("SeptGlassEdge", "glass edge"), ("pane.frag", "pane glass"), ("SetEtch", "boxed button"),
                   ("Theme.surface", "surface fill"), ("Theme.panelMid", "panel body"), ("swWeave, Theme.aFocus", "foot marks")):
    ok(gone not in plate, "WinBars: no %s is drawn on the strip (`%s` is gone)" % (what, gone))
fills = re.findall(r"Rectangle \{[^{}]*\}", plate, re.S)
ok(all(re.search(r'color: "transparent"', f) or re.search(r"(?:width: 1;|height: 1;|width: 6; height: 6)", f) for f in fills) and len(fills) >= 6,
   "WinBars: every rectangle left on the strip is a one-pixel line of a glyph, an empty frame or the 6 px pin: nothing is a box (%d checked)" % len(fills))
ok(re.search(r"Row \{\s*id: mark\s*anchors\.centerIn: parent", plate) is not None, "WinBars: icon + title are one group, centred on the strip")
ok(plate.find("id: appIcon") < plate.find("id: ttl") < plate.find("id: pin") and plate.find("id: mark") < plate.find("id: appIcon") and plate.find("id: pin") < plate.find("id: buttons"),
   "WinBars: the group is icon, title, then the always-on-top pin; the controls are apart from it")
ok("style: Text.Outline" in plate and "styleColor: Theme.keepVoid_" in plate and "elide: Text.ElideRight" in plate and "font.pixelSize: Theme.tBody" in plate,
   "WinBars: the title keeps its size and face, cuts short with an ellipsis, and carries a one-pixel outline so it reads over a light window")
ok(re.search(r"readonly property bool shown: slot\.hot\s+opacity: buttons\.shown \? 1 : 0\s+Behavior on opacity \{ NumberAnimation \{ duration: Theme\.durQuick \} \}", plate) is not None,
   "WinBars: the controls are clear at rest and fade in while the pointer is on the strip")
ok(all(re.search(r"id: %sArea\s+anchors\.fill: parent\s+enabled: buttons\.shown" % n, plate) for n in ("min", "max", "close")),
   "WinBars: a control that is not showing takes no click (minimise, maximise, close)")
ok("HoverHandler { id: slotHover }" in wb and re.search(r"readonly property bool hot: slotHover\.hovered \|\| grab\.containsMouse \|\| grab\.pressed\s*\|\| minArea\.containsMouse \|\| maxArea\.containsMouse \|\| closeArea\.containsMouse\s*\|\| slot\.touched\n", wb) is not None,
   "WinBars: `hot` is the pointer anywhere on the strip, a press on it, the pointer on a control, or a finger's tap a moment ago")
ok("property bool touched: false" in wb and "Timer { id: touchHold; interval: 4000; onTriggered: slot.touched = false }" in wb
   and "if (mouse.source !== Qt.MouseEventNotSynthesized) { slot.touched = true; touchHold.restart(); }" in wb,
   "WinBars: a finger has no hover, so a tap on the strip shows the controls for 4 s (touch only: a mouse click never sets it)")
ok("component BareGlyph: Item" in wb and plate.count("BareGlyph {") == 3 and "halo: buttons.shown" in plate and "model: bareGlyph.halo ? 4 : 0" in wb,
   "WinBars: glyphs carry their own one-pixel outline, built only while they show")
grab = re.search(r"MouseArea \{\s*id: grab(.*?)onCanceled: WinDeco\.cancelDrag\(\)", plate, re.S)
g = grab.group(1) if grab else ""
ok(grab is not None and "anchors.fill: parent" in g and all(k in g for k in ("WinDeco.press(slot.modelData, g.x, g.y)", "WinDeco.motion(g.x, g.y)", "WinDeco.release(g.x, g.y)",
   "WinDeco.toggleMax(slot.modelData)", "WinDeco.openMenu(slot.modelData, g.x, g.y, root.monName)", "WinDeco.lower(slot.modelData)", "now - root.lastClickAt < 400")),
   "WinBars: the whole strip is still the handle: drag anywhere, double-click to maximise, right-click menu, middle-click to lower")
ok("mask: Region { id: maskRoot }" in wb and "maskRoot.regions = l;" in wb and "model: root.rects.length" in wb
   and "readonly property var rects: WinDeco.inputRects.filter(function (r) { return r.mon === root.monName; })" in wb,
   "WinBars: the input mask is built from WinDeco's rectangles exactly as before")
ok("WinDeco.frames++;" in wb and "fragmentShader: Qt.resolvedUrl(\"shaders/winbar_cut.frag.qsb\")" in wb, "WinBars: the frame counter and the cut-away pass (a window lying over a strip hides it) are still there")
ok("Animation.Infinite" not in wb and re.search(r"running: true", wb) is None and len(re.findall(r"\bTimer \{", wb)) == 3 and "repeat: true" not in wb,
   "WinBars: nothing runs on its own (no endless animation, no repeating timer; three one-shot timers: the two old ones and the finger's 4 s)")
deco = code("WinDeco.qml")
ok("readonly property int barH: 36" in deco and "readonly property int gap: 6" in deco, "WinDeco: the strip's height and its gap above the window are unchanged (the grab area is the same size)")

# the width rule, run
room = re.search(r"readonly property real room: ([^\n]+)", plate); ctl = re.search(r"readonly property real ctlRoom: ([^\n]+)", plate)
tw = re.search(r"id: ttl\s+anchors\.verticalCenter: parent\.verticalCenter\s+width: (.*?)\n\s+textFormat", plate, re.S)
hot = re.search(r"readonly property bool hot: (.*?slot\.touched)\n", wb, re.S)
node = shutil.which("node")
if not (room and ctl and tw and hot):
    ok(False, "the title's width rule and `hot` could not be taken out of the QML to run them")
elif not node:
    note("node not found: the width rule (1,400 cases) and the `hot` table did NOT run")
else:
    hexpr = " ".join(hot.group(1).split())
    JS = r"""
const ROOM = %s, CTL = %s, TW = %s, HOT = %s;
const ev = (e, scope) => (new Function("scope", "with (scope) { return (" + e + "); }"))(scope);
const Theme = { s5: 12, s4: 8 };
let worst = Infinity, clipped = 0, n = 0, centred = true;
for (let W = 150; W <= 2000; W += 37) for (const T of [0, 20, 80, 240, 700, 1500, 4000]) for (const pinned of [false, true]) for (const btnW of [0, 96]) {
    const buttons = { visible: btnW > 0, width: btnW };
    const face = { width: W }; face.ctlRoom = ev(CTL, { buttons, face, Theme }); face.room = ev(ROOM, { face, Theme, Math });
    const appIcon = { width: 18 }, mark = { spacing: Theme.s4 }, pin = { visible: pinned, width: 6 };
    const w = ev(TW, { implicitWidth: T, face, appIcon, mark, pin, Math });
    const markW = appIcon.width + mark.spacing + w + (pinned ? mark.spacing + pin.width : 0);
    const right = (W + markW) / 2, left = (W - markW) / 2, limit = W - face.ctlRoom - Theme.s5;
    n++; if (w < T) clipped++;
    if (face.room >= appIcon.width + mark.spacing + (pinned ? mark.spacing + pin.width : 0)) worst = Math.min(worst, limit - right);
    centred = centred && Math.abs((left + right) / 2 - W / 2) < 1e-9 && w >= 0;
}
const names = ["slotHover.hovered", "grab.containsMouse", "grab.pressed", "minArea.containsMouse", "maxArea.containsMouse", "closeArea.containsMouse"];
const table = [];
for (let m = 0; m < 128; m++) {
    const sc = { slotHover: { hovered: !!(m & 1) }, grab: { containsMouse: !!(m & 2), pressed: !!(m & 4) }, minArea: { containsMouse: !!(m & 8) }, maxArea: { containsMouse: !!(m & 16) }, closeArea: { containsMouse: !!(m & 32) }, slot: { touched: !!(m & 64) } };
    table.push(ev(HOT, sc) === (m !== 0));
}
console.log(JSON.stringify({ n, clipped, worst, centred, hot: table.every(Boolean) }));
""" % tuple(json.dumps(" ".join(x.split())) for x in (room.group(1), ctl.group(1), tw.group(1), hexpr))
    run = subprocess.run([node, "-e", JS], capture_output=True, text=True, timeout=30)
    if run.returncode != 0:
        ok(False, "node could not run the width rule as written: " + run.stderr.strip().split("\n")[-1][:200])
    else:
        o = json.loads(run.stdout)
        ok(o["n"] == 1428 and o["centred"] and o["worst"] >= -1e-9 and o["clipped"] > 0,
           "run: over %d strip / title / pin / control cases the group stays centred and its right end never passes the controls' room (closest: %.1f px clear; %d titles cut short)" % (o["n"], o["worst"], o["clipped"]))
        ok(o["hot"], "run: `hot` is false only when the pointer is nowhere on the strip, nothing is pressed and no finger tapped just now (all 128 cases)")

print("test_p1t6_velvet_title: %s" % ("PASS" if not bad else "FAIL (%d)" % bad))
sys.exit(1 if bad else 0)
