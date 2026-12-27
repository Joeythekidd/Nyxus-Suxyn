#!/usr/bin/env python3
"""P1-T7 (T-0028): the glass kept, its plum a little more in the corners; the Calendar without boxes; the window edge;
filled symbolic icons; the last screen standing.

Cycle 2 (the owner, 12-18: "keep the current glass theme ... fix the blocks ... have that color in the corners show just
a bit more"): the body is NOT washed. The middle of every glass surface stays what it was.

  1. Corners. Theme.glassRichPlum (the pools' peak) is the same plum a quarter brighter, and a card's pools reach a little
     further toward that peak (Theme.glassCornerGain, StartSlab's default). The shader is untouched; its pool maths is run
     here to show that where the glass was black it is still black. The GTK sheets keep their ground and a window gains
     the two corner pools; the Python palette (both copies byte-identical), nyxus_glass and nyxus_chrome's window rule
     write the same two pools. AppWindow carries no body wash.
  2. The window controls' hover in both GTK sheets is a disc of fixed radius, and the sheets still parse in real GTK.
  3. The focused window's edge. T-0180 (the owner, 12-23: no purple round the windows): the velvet edge this ticket
     drew is taken back; it is the white glint fading into Onyx again, the same in Prefs (first paint) and BorderPulse,
     and the halo is black.
  4. No symbolic icon in icons/NYXUS-Dark is stroke-only (GTK 4 draws a symbolic icon from its fills: a stroke-only
     icon is an empty button). Each one is also rendered, when librsvg is there, with its strokes taken out.
  5. Prefs.isTvName, run as written in node: when every connected screen would be a television, none is.
  6. The Calendar: today / the chosen day is a pool behind its date that ends at nothing, not a held plate.

Run: PYTHONDONTWRITEBYTECODE=1 python3 tests/test_p1t7_velvet_bodies.py     (exit 0 = PASS)
"""
import json, pathlib, re, shutil, subprocess, sys

repo = pathlib.Path(__file__).resolve().parent.parent
qs = repo / "quickshell"
bad = 0
def ok(cond, msg):
    global bad
    print(("PASS " if cond else "FAIL ") + msg)
    if not cond: bad += 1
def note(msg): print("NOTE " + msg)
def read(p): return (repo / p).read_text(encoding="utf-8")
def code(text): return re.sub(r"//[^\n]*", "", text)

# T-0209: a token's high-contrast value stands before its usual one (`highContrast ? strong : usual`); the usual one is read here
theme, prefs, pulse = re.sub(r'highContrast \? (?:"[^"]*"|[\w.]+|Qt\.rgba\([^)]*\)|\[[^\]]*\]) : ', "", read("quickshell/Theme.qml")), read("quickshell/Prefs.qml"), read("quickshell/BorderPulse.qml")

# ---------------------------------------------------------------- 1. one velvet plum
def tok(name):
    m = re.search(r"readonly property color %s:\s*([^\n]+)" % name, theme)
    if not m: return None
    v = m.group(1).split("//")[0].strip()
    if re.fullmatch(r"[A-Za-z0-9_]+", v): return tok(v)             # an alias (swaW: mbW)
    h = re.fullmatch(r'"#([0-9a-fA-F]{6})"', v)
    if h: return tuple(int(h.group(1)[i:i + 2], 16) for i in (0, 2, 4))
    q = re.fullmatch(r"Qt\.rgba\(([^,]+),([^,]+),([^,]+),([^)]+)\)", v)
    if q: return tuple(int(eval(x, {"__builtins__": {}}) * 255 + 0.5) for x in q.groups()[:3])
    return None
def lin(c): c /= 255.0; return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4
def lum(c): return 0.2126 * lin(c[0]) + 0.7152 * lin(c[1]) + 0.0722 * lin(c[2])
def ratio(a, b): la, lb = sorted((lum(a), lum(b)), reverse=True); return (la + 0.05) / (lb + 0.05)
hx = lambda c: "#%02X%02X%02X" % c
MID, LIT = (0x4C, 0x0C, 0x5C), (0x7B, 0x24, 0x91)
WAS, GROUND, POOL = (16.5, 4.4, 15.3), (0x11, 0x04, 0x0F), (85, 20, 75)
PLUM = tok("glassRichPlum")
m = re.search(r"readonly property color glassRichPlum: Qt\.rgba\(([0-9.]+)/255, ([0-9.]+)/255, ([0-9.]+)/255, 1\)", theme)
raw = tuple(float(x) for x in m.groups()) if m else (0, 0, 0)
lift = [raw[k] / WAS[k] for k in range(3)]
# T-0181 (the owner, 12-23: "get my layed glass color back"): the peak and the reach are the 12-12 pick again, not the 12-18 lift
ok(PLUM == (17, 4, 15) and raw == WAS,
   "Theme.glassRichPlum is the owner's pick of 12-12 again, each channel x%.2f (#11040F -> %s)" % (lift[0], hx(PLUM) if PLUM else None))
m = re.search(r"readonly property real  glassCornerGain: ([0-9.]+)\n", theme)
gain = float(m.group(1)) if m else 0
slab = code(read("quickshell/StartSlab.qml"))
ok(gain == 1.0 and "property real richGain: Theme.glassCornerGain" in slab and "richGain: slab.richGain" in slab,
   "Theme.glassCornerGain is %.2f (1, as on 12-12) and it is StartSlab's default reach (a card, Start, a popup)" % gain)
# T-0185, changed: it demanded calTodayPool == #4C0C5C. The owner, 2026-12-24 ("theres purple in my system as well that all
# needs to go too system wide"): the plum has its own name and the older looks keep it. Changed again the same night: the
# pool was first the glass's own tone (26,23,28); the owner then picked the Control Board's wine as the one accent on
# small things lying on the glass ("add that same color throught the system wherre ever it would look best", and of the
# picture with it "this is the winner"), so the pool is 52,14,40, with a line and a graph value of the same wine.
ok(tok("velvetPlum") == MID and tok("poolGlass") == (52, 14, 40) and tok("wineLine") == (112, 24, 72) and tok("wineGraph") == (157, 58, 111)
   and re.search(r"readonly property color calTodayPool: mxBleed \? poolGlass : velvetPlum\n", theme) is not None,
   "Theme.velvetPlum is #4C0C5C; a lit day's pool (calTodayPool) is that in the older looks and the wine 52,14,40 in black-from-the-glass")
words = {n: tok(n) for n in ("swaW", "swaT1", "swaT2", "swaT3")}
floors = {"swaW": 15.0, "swaT1": 15.0, "swaT2": 7.0, "swaT3": 4.5}
got = {n: round(ratio(c, PLUM), 2) for n, c in words.items() if c and PLUM}
ok(len(got) == 4 and all(got[n] >= floors[n] for n in got), "the words on the pools' peak: %s (floors %s)" % (got, floors))
ok(ratio(words["swaW"], LIT) >= 7.0 and ratio(words["swaT1"], MID) >= 12.0,
   "white on the brightest plum the edge uses (#7B2491) is %.2f:1; the words on a lit day's pool at its fullest (#4C0C5C) %.2f:1"
   % (ratio(words["swaW"], LIT), ratio(words["swaT1"], MID)))

# the shader's own pool maths (shaders/sept/rich.frag, not changed by this ticket), run over a grid for the old and the new reach
frag = read("quickshell/shaders/sept/rich.frag")
pm = re.search(r"float t = pool\(uv, vec2\(([0-9.]+), ([0-9.]+)\), vec2\(([0-9.]+), ([0-9.]+)\)\) \+ ([0-9.]+) \* pool\(uv, vec2\(([0-9.]+), ([0-9.]+)\), vec2\(([0-9.]+), ([0-9.]+)\)\);", frag)
ok(pm is not None and "t = clamp(t * geom.z, 0.0, 1.0);" in frag
   and "float pool(vec2 uv, vec2 c, vec2 rad) { return 1.0 - smoothstep(0.0, 1.0, length((uv - c) / rad)); }" in frag
   and "vec3 c = t > 0.0 ? max(plum.rgb * t + n, vec3(0.0)) : vec3(0.0);" in frag,
   "rich.frag: two pools, multiplied by the reach and stopped at 1, then the plum times that (the maths run below)")
if pm:
    c1x, c1y, r1x, r1y, w2, c2x, c2y, r2x, r2y = (float(x) for x in pm.groups())
    def pool_at(u, v, cx, cy, rx, ry):
        d = min(1.0, (((u - cx) / rx) ** 2 + ((v - cy) / ry) ** 2) ** 0.5); return 1.0 - d * d * (3 - 2 * d)
    def t_at(u, v, g): return max(0.0, min(1.0, (pool_at(u, v, c1x, c1y, r1x, r1y) + w2 * pool_at(u, v, c2x, c2y, r2x, r2y)) * g))
    grid = [(i / 40.0, j / 40.0) for i in range(41) for j in range(41)]
    black = [(u, v) for u, v in grid if t_at(u, v, 1.0) == 0.0]
    ok(len(black) > 150 and all(t_at(u, v, gain) == 0.0 for u, v in black),
       "run: %d of %d grid points of a card were true black; every one of them is still true black at the new reach" % (len(black), len(grid)))
    ok(all(t_at(u, v, gain) <= 1.0 and t_at(u, v, gain) >= t_at(u, v, 1.0) for u, v in grid) and t_at(0.5, 0.5, gain) < 0.01,
       "run: nowhere past the peak, nowhere dimmer than before, and the middle of a card is %.4f of the peak (it was %.4f)" % (t_at(0.5, 0.5, gain), t_at(0.5, 0.5, 1.0)))
    c0, c1 = t_at(0.02, 0.03, 1.0), t_at(0.02, 0.03, gain)
    ok(c1 == c0 and (c1 * raw[0]) / (c0 * WAS[0]) == 1.0,
       "run: a card's lit corner is %.2f of the peak and stays %.2f; with the colour that is x%.2f (the 12-12 glass, no lift)" % (c0, c1, (c1 * raw[0]) / (c0 * WAS[0])))
aw = code(read("quickshell/AppWindow.qml"))
ok("velvetVeil" not in aw and "Theme.glassRichPlum" not in aw and "richGain: Theme.rdGlassGain" in aw and 'color: "transparent"' in aw,
   "AppWindow: no wash over the glass body (cycle 1's veil is gone); the one glass recipe, used as before")
ok("`#150613`" in read("docs/DESIGN-GUIDE.md"), "docs/DESIGN-GUIDE.md lists the plum glass at its new value")

# T-0208, changed: a window that is see-through on purpose (the desktop's icon layer) carries no pools; they lit the sky.
POOL_RULE = ("window.background:not(.popup):not(.tooltip):not(.menu):not(.nyx-transparent) {\n"
             "  background-image: radial-gradient(ellipse 62% 48% at 17% 11%, rgba(85, 20, 75, 0.24) 0%, rgba(85, 20, 75, 0) 70%),\n"
             "    radial-gradient(ellipse 72% 38% at 52% 97%, rgba(85, 20, 75, 0.16) 0%, rgba(85, 20, 75, 0) 68%);\n"
             "  background-size: 100% 100%, 100% 100%; background-position: 0 0, 0 0; background-repeat: no-repeat, no-repeat;\n}\n")
for v in ("3", "4"):
    css = read("gtk-%s.0/gtk.css" % v)
    plain = re.sub(r"[ \t]*/\*.*?\*/\n?", "", css, flags=re.S)
    ok("#19011F" not in css and css.count("#11040F") >= 9 and "@define-color window_bg_color #11040F;" in css
       and "window.background, .background { background-color: #11040F; background-image: none; }" in css,
       "gtk-%s.0: the window ground is what it was, #11040F, in all %d places (no body wash)" % (v, css.count("#11040F")))
    ok(plain.count(POOL_RULE) == 1 and plain.index("window.background, .background { background-color: #11040F;") < plain.index(POOL_RULE),
       "gtk-%s.0: a real window (not a menu, tooltip or popup) carries the two corner pools over that ground, each the whole window's size, each ending at nothing" % v)
    hov = re.search(r"windowcontrols button:hover, button\.titlebutton:hover \{([^}]*)\}", plain)
    clo = re.search(r"windowcontrols button\.close:hover, button\.titlebutton\.close:hover \{([^}]*)\}", plain)
    ok(hov is not None and "radial-gradient(circle, rgba(243, 238, 242, 0.12) 0px, rgba(243, 238, 242, 0.12) 10.5px, rgba(243, 238, 242, 0) 11.5px)" in hov.group(1)
       and "background-color: transparent" in hov.group(1) and "color: #FFFFFF" in hov.group(1),
       "gtk-%s.0: a window control's hover is a disc of fixed radius (10.5 px), not a filled box" % v)
    ok(clo is not None and "radial-gradient(circle, rgba(255, 92, 122, 0.14) 0px" in clo.group(1) and "rgba(255, 92, 122, 0) 11.5px)" in clo.group(1)
       and "border-color: transparent" in clo.group(1) and "color: #FF5C7A" in clo.group(1),
       "gtk-%s.0: close hovers to a red disc with its ring drawn in the disc (no box border)" % v)
gate = subprocess.run([sys.executable, "-I", str(repo / "scripts/check-gtk-css.py")], capture_output=True, text=True, timeout=180, cwd=str(repo))
ok(gate.returncode == 0, "scripts/check-gtk-css.py (both sheets through the real toolkits' parsers): rc %d %s" % (gate.returncode, (gate.stdout + gate.stderr).strip().split("\n")[-1][:160]))

opt_b, skel_b = (repo / "opt/nyxus/nyxus_palette.py").read_bytes(), (repo / "skel/nyxus/nyxus_palette.py").read_bytes()
ok(opt_b == skel_b, "opt/nyxus/nyxus_palette.py and skel/nyxus/nyxus_palette.py are byte-identical (%d bytes)" % len(opt_b))
A_ON, A_OUT, C_ON, C_OUT = "rgba(85, 20, 75, 0.360)", "rgba(85, 20, 75, 0.000)", "rgba(85, 20, 75, 0.260)", "rgba(85, 20, 75, 0.000)"
# imported for real, with NYXUS_APP_DIR on this tree: the modules put that (or the INSTALLED /opt/nyxus) first on their path
run = subprocess.run([sys.executable, "-I", "-c",
    "import sys, json; sys.dont_write_bytecode = True; sys.path.insert(0, sys.argv[1]); import nyxus_palette as p, nyxus_glass as g; "
    "print(json.dumps({'file': p.__file__, 'gfile': g.__file__, 'stack': g.glass_stack(), "
    "'pal': {k: getattr(p, k) for k in ('BLEED_A', 'BLEED_A_OUT', 'BLEED_B', 'BLEED_C', 'BLEED_C_OUT', 'VOID', 'WHITE_OFF')}}))",
    str(repo / "opt/nyxus")], capture_output=True, text=True, timeout=60, env=dict(__import__("os").environ, NYXUS_APP_DIR=str(repo / "opt/nyxus"), PYTHONDONTWRITEBYTECODE="1"))
try: got = json.loads(run.stdout.strip().split("\n")[-1])
except (ValueError, IndexError): got = {}
pal = got.get("pal", {})
ok(got.get("file") == str(repo / "opt/nyxus/nyxus_palette.py") and got.get("gfile") == str(repo / "opt/nyxus/nyxus_glass.py"),
   "the palette and nyxus_glass imported for this check are this tree's own (%s)" % (run.stderr.strip()[-160:] or got.get("file")))
ok((pal.get("BLEED_A"), pal.get("BLEED_A_OUT"), pal.get("BLEED_C"), pal.get("BLEED_C_OUT")) == (A_ON, A_OUT, C_ON, C_OUT),
   "the palette, imported: pools 1 and 3 are the corner plum #55144B at 0.36 and 0.26, each fading to nothing in its own colour")
ok(pal.get("BLEED_B") == "rgba(153, 150, 154, 0.070)" and pal.get("VOID") == "#050407" and pal.get("WHITE_OFF") == "#f3eef2",
   "the palette: pool 2 (the light), the void and the words are as they were")
stack = re.sub(r"\s+", " ", got.get("stack", ""))
ok("radial-gradient(ellipse 62% 48% at 17% 11%, " + A_ON + " 0%, " + A_OUT + " 70%)" in stack and "radial-gradient(ellipse 72% 38% at 52% 97%, " + C_ON + " 0%, " + C_OUT + " 68%)" in stack,
   "nyxus_glass.glass_stack(), run: a helper app's window (apply_glass) is built with those two pools")
glass = read("opt/nyxus/nyxus_glass.py")
ok('BLEED_A = "%s"; BLEED_A_OUT = "%s"' % (A_ON, A_OUT) in glass and 'BLEED_C = "%s"; BLEED_C_OUT = "%s"' % (C_ON, C_OUT) in glass,
   "nyxus_glass.py: its no-palette fallback writes the same two pools")
chrome = read("opt/nyxus/nyxus_chrome.py")
blocks = re.findall(r"radial-gradient\(ellipse 62% 48% at 17% 11%,\s*(rgba\([^)]*\))\s*0%,\s*(rgba\([^)]*\))\s*70%\),\s*radial-gradient\(ellipse 44% 58% at 83% 74%,\s*(rgba\([^)]*\))\s*0%,"
                    r"\s*(rgba\([^)]*\))\s*72%\),\s*radial-gradient\(ellipse 72% 38% at 52% 97%,\s*(rgba\([^)]*\))\s*0%,\s*(rgba\([^)]*\))\s*68%\)", chrome)
off = ("rgba(149, 146, 151, 0.000)", "rgba(149, 146, 151, 0.000)", "rgba(122, 119, 123, 0.000)", "rgba(122, 119, 123, 0.000)", "rgba(98, 96, 100, 0.000)", "rgba(98, 96, 100, 0.000)")
ok(len(blocks) == 4 and blocks[0] == (A_ON, A_OUT, "rgba(122, 119, 123, 0.000)", "rgba(122, 119, 123, 0.000)", C_ON, C_OUT) and all(b == off for b in blocks[1:]),
   "nyxus_chrome.py: the WINDOW rule's pools 1 and 3 are on with the palette's numbers; cards, the frame and menus / dialogs are as they were (3 blocks still off)")
ok("@define-color window_bg_color              #0a080c;" in chrome and chrome.count("#110e13") >= 8,
   "nyxus_chrome.py: its grounds (#0a080c, #110e13) are untouched: the middle of a helper app's window is what it was")
upd = read("opt/nyxus/nyxus_updater.py")
ok("230, 232, 238" not in upd and upd.count("rgba(243, 238, 242, ") >= 5, "nyxus_updater.py: no cool grey (230, 232, 238) left; those five are the words' own white")

# ---------------------------------------------------------------- 3. the focused window's edge
m = re.search(r'const glassEdge = "([^"]+)";', prefs)
edge = m.group(1) if m else ""
stops = re.findall(r"rgba\(([0-9a-f]{8})\)", edge)
ok(stops == ["ffffffc2", "ffffff1a", "050407ff"] and edge.endswith(" 45deg"), "Prefs first paint: the white glint, a breath of white, Onyx at 45deg (T-0180; it was white, #7B2491, #7B2491, #4C0C5C) (%s)" % edge)
ok('const glassEdgeOff = "rgba(0504078c) rgba(05040754) 135deg";' in prefs and 'const inBleed = "rgba(0504078c) rgba(05040754)";' in pulse,
   "a window that is not focused still simply ends in black (unchanged)")
pc = code(pulse)
ok(not any(w in pc for w in ("cVelvetLit", "cVelvetDeep", "cGlintSoft")) and not re.search(r"7b2491|4c0c5c|ead8ee", pc, re.I),
   "BorderPulse: the three velvet edge tokens (#7B2491, #4C0C5C, the soft white #EAD8EE) are gone (T-0180)")
ok('parts = ["rgba(ffffff" + Math.round(255 * (0.62 + 0.14 * (1 - t) + 0.24 * k)).toString(16).padStart(2, "0") + ")", "rgba(ffffff1a)", "rgba(050407ff)"];' in pc,
   "BorderPulse writes the same three stops; the glint keeps its strength formula (0.62 .. 1.0) and is pure white")
ok('const shCol = bleed ? "050407" :' in pc and 'const shColIn = bleed ? "050407" :' in pc,
   "the halo round the focused window is black (T-0180; it was the edge's velvet plum); round the others it stays black")
ok("readonly property bool _tone: Theme.mxBleed && !Theme.lookMagma" in pc
   and "readonly property bool _beatLive: !root._tone && Beat.enabled && Beat.hot && !Prefs.reducedMotion" in pc,
   "the edge is still under this look exactly as before (no beat, no fade)")

# ---------------------------------------------------------------- 4. symbolic icons
SHAPES = ("path", "circle", "rect", "ellipse", "polygon", "polyline", "line")
icons = sorted((repo / "icons/NYXUS-Dark").rglob("*-symbolic.svg"))
def shapes(text):
    out = []
    groups = dict(re.findall(r"<(?:svg|g)\b[^>]*?\b(fill|stroke)=\"([^\"]+)\"", text))
    for tag, attrs in re.findall(r"<(%s)\b([^>]*)>" % "|".join(SHAPES), text, re.S):
        a = dict(re.findall(r'([a-zA-Z-]+)="([^"]*)"', attrs))
        st = dict(kv.split(":", 1) for kv in a.get("style", "").split(";") if ":" in kv)
        fill = (st.get("fill") or a.get("fill") or groups.get("fill") or "black").strip()
        stroke = (st.get("stroke") or a.get("stroke") or groups.get("stroke") or "none").strip()
        out.append((tag, "none" if tag == "line" else fill, stroke))
    return out
empty = [str(f.relative_to(repo)) for f in icons if not any(fill != "none" for _t, fill, _s in shapes(f.read_text(encoding="utf-8")))]
ok(len(icons) >= 53 and not empty, "icons/NYXUS-Dark: %d symbolic icons, none stroke-only (stroke-only: %s)" % (len(icons), empty[:5]))
close = read("icons/NYXUS-Dark/scalable/actions/window-close-symbolic.svg")
ok("stroke" not in close and 'fill="#ff2d55"' in close and close.count("<path") == 1 and close.count("Z") == 2,
   "window-close-symbolic.svg: two filled bars (the cross), no stroke anywhere, in its own red")
converted = [f for f in icons if "stroke" not in f.read_text(encoding="utf-8")]
ok(len(converted) >= 26, "%d symbolic icons carry no stroke at all (the 26 that were stroke-only among them)" % len(converted))
try:
    import gi
    gi.require_version("Rsvg", "2.0")
    from gi.repository import Rsvg
    import cairo
    def covered(text):
        h = Rsvg.Handle.new_from_data(text.encode("utf-8")); s = cairo.ImageSurface(cairo.FORMAT_ARGB32, 96, 96); c = cairo.Context(s)
        r = Rsvg.Rectangle(); r.x = r.y = 0; r.width = r.height = 96
        h.render_document(c, r); s.flush(); d = s.get_data()
        return sum(1 for i in range(3, len(d), 4) if d[i] > 127)
    thin = []
    for f in icons:
        t = f.read_text(encoding="utf-8")
        fills_only = re.sub(r'\sstroke(-[a-z]+)?="[^"]*"', "", t)          # what a fills-only reader (GTK 4's recolouring) is left with
        fills_only = re.sub(r"stroke(-[a-z]+)?:[^;\"]*;?", "", fills_only)
        n = covered(fills_only)
        if n < 150: thin.append((f.name, n))
    ok(not thin, "rendered with every stroke taken out (96 x 96): each of the %d icons still covers at least 150 px (too little: %s)" % (len(icons), thin[:4]))
    old = '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" width="24" height="24"><path d="M6.5 6.5 L17.5 17.5 M17.5 6.5 L6.5 17.5" fill="none"/></svg>'
    ok(covered(old) == 0 and covered(close) > 600, "the same reader on the old stroke-only cross draws 0 px; the new one %d px" % covered(close))
except Exception as e:                                                   # no librsvg / pycairo on this machine
    note("librsvg or pycairo not available (%s): the icons were NOT rendered here, only read" % type(e).__name__)

# ---------------------------------------------------------------- 5. the last screen standing
def fn(text, name, args):
    a = text.find("function %s(%s)" % (name, args))
    if a < 0: return ""
    b = text.find("\n    }", a)
    return text[a:b + 6] if b > 0 else ""
P = {n: fn(prefs, n, a) for n, a in (("_tvByRule", "n"), ("isTvName", "name"))}
JS = r"""
function run(o) {
    const prefs = { arcadeMode: !!o.legacy, floorEnabled: !!o.legacy, _settingsRead: o.read !== false, tvScreen: o.tv || "" };
    const Quickshell = { screens: (o.screens || []).map(n => n === null ? null : ({ name: n })) };
    %(_tvByRule)s
    prefs._tvByRule = _tvByRule;
    %(isTvName)s
    return (o.ask || o.screens || []).map(n => isTvName(n));
}
const C = {
  legacyBoth:    { legacy: true, screens: ["eDP-1", "HDMI-A-1"] },
  hdmiBoth:      { tv: "HDMI-A-1", screens: ["eDP-1", "HDMI-A-1"] },
  hdmiAlone:     { tv: "HDMI-A-1", screens: ["HDMI-A-1"] },
  unreadTwoHdmi: { read: false, screens: ["HDMI-A-1", "HDMI-A-2"] },
  namedBoth:     { tv: "DP-2", screens: ["eDP-1", "DP-2"] },
  namedAlone:    { tv: "DP-2", screens: ["DP-2"] },
  namedAway:     { tv: "DP-2", screens: ["eDP-1"], ask: ["eDP-1", "DP-2"] },
  none:          { tv: "none", legacy: true, screens: ["HDMI-A-1"] },
  unreadAlone:   { read: false, screens: ["HDMI-A-1"] },
  unreadBoth:    { read: false, screens: ["eDP-1", "HDMI-A-1"] },
  noScreens:     { tv: "HDMI-A-1", screens: [], ask: ["HDMI-A-1", "eDP-1"] },
  holes:         { tv: "HDMI-A-1", screens: [null, "HDMI-A-1"], ask: ["HDMI-A-1"] },
  onlyHoles:     { tv: "HDMI-A-1", screens: [null, ""], ask: ["HDMI-A-1"] },
  blank:         { tv: "HDMI-A-1", screens: ["eDP-1", "HDMI-A-1"], ask: ["", null, undefined] },
};
const out = {}; for (const k in C) out[k] = run(C[k]);
console.log(JSON.stringify(out));
"""
ok(all(P.values()) and "Quickshell.screens" in P["isTvName"] and "Quickshell.screens" not in P["_tvByRule"] and code(prefs).count('indexOf("HDMI")') == 1,
   "Prefs: the rule for one name is _tvByRule (HDMI is compared in one place: before settings are read); isTvName adds the look at the connected screens")
node = shutil.which("node")
if not all(P.values()): ok(False, "the two functions could not be taken out of Prefs.qml to run them")
elif not node: note("node not found: the last-screen-standing cases (14 of them) did NOT run")
else:
    r = subprocess.run([node, "-e", JS % P], capture_output=True, text=True, timeout=30)
    if r.returncode != 0: ok(False, "node could not run the functions as written: " + r.stderr.strip().split("\n")[-1][:200])
    else:
        o = json.loads(r.stdout)
        ok(o["hdmiBoth"] == [False, True] and o["namedBoth"] == [False, True] and o["unreadBoth"] == [False, True],
           "run: with a desktop screen beside it the television is the television (named, and before settings are read)")
        ok(o["legacyBoth"] == [False, False], "run: an old floor_enabled / arcade value makes no screen a television (T-0038)")
        ok(o["hdmiAlone"] == [False] and o["namedAlone"] == [False] and o["unreadAlone"] == [False],
           "run: the television alone is a desktop screen, so the taskbar and Settings can be reached (named, before settings are read)")
        ok(o["unreadTwoHdmi"] == [False, False], "run: two HDMI screens and nothing else: neither is held back")
        ok(o["namedAway"] == [False, True], "run: asked about a named television that is unplugged while the laptop screen is there: still the television (it gets no chrome when it comes back)")
        ok(o["none"] == [False], "run: \"none\" is no television")
        ok(o["noScreens"] == [True, False] and o["holes"] == [False] and o["onlyHoles"] == [True],
           "run: with no screen known yet the rule alone answers; an entry with no name is not counted as a desktop screen (so the television beside it is not left bare)")
        ok(o["blank"] == [False, False, False], "run: an empty, null or undefined name is never a television")

# ---------------------------------------------------------------- 6. the Calendar without boxes
cal = code(read("quickshell/CalendarApp.qml"))
ok("hot: cellHov.hovered || ((cell.isToday || cell.isSel) && !Theme.mxBleed) || cell.dropHere" in cal,
   "Calendar: under the glass look a day's plate is held only by the pointer or a drop, not by being today or chosen (that was the box)")
m = re.search(r"Shape \{\s*id: todayPool(.*?)\n {36}\}\n", cal, re.S)
pool = m.group(1) if m else ""
st = re.findall(r"GradientStop \{ position: ([0-9.]+); color: Theme\.soften\(Theme\.calTodayPool, ([0-9.]+)\) \}", pool)
ok(len(st) == 4 and [float(a) for _p, a in st] == sorted((float(a) for _p, a in st), reverse=True) and float(st[-1][0]) == 1.0 and float(st[-1][1]) == 0.0
   and float(st[0][1]) <= 0.7 and "RadialGradient" in pool and "visible: Theme.mxBleed && (cell.isToday || cell.isSel)" in pool,
   "Calendar: today / the chosen day is a round pool of #4C0C5C that only ever falls, and is nothing at its rim (stops %s)" % st)
ok("import QtQuick.Shapes" in cal and "x: dnum.x + dnum.width / 2 - reach; y: dnum.y + dnum.height / 2 - reach" in pool
   and "width: 2 * reach; height: 2 * reach" in pool and "centerX: todayPool.reach; centerY: todayPool.reach" in pool and "centerRadius: todayPool.reach" in pool
   and re.search(r"\n\s*Text \{\s*\n\s*id: dnum\b", cal) is not None,
   "Calendar: the pool's middle is the date's middle, and it is a whole circle inside its own square (nothing cuts it)")

print("test_p1t7_velvet_bodies: %s" % ("PASS" if not bad else "FAIL (%d)" % bad))
sys.exit(1 if bad else 0)
