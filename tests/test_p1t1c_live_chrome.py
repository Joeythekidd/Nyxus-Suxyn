#!/usr/bin/env python3
"""P1-T1c: the LIVE Python apps' chrome is bare and white-only (owner-approved PRP-0019 follow-up, 2026-12-18). Holds:

  1. opt/nyxus/nyxus_chrome.py says the window's own controls (minimise / maximise / close) LAST: CONTROLS_CSS is bare
     (no body, no border, no shadow, no disc behind the glyph), the wash under the hand is a drawn disc, close is the
     look's red, and the sheet is installed on a rung above every other sheet the Python apps load (the glass sheet's
     plain `button` rule one rung above the chrome is what put the boxes back).
  2. opt/nyxus/nyxus_appkit.py has `on_glass`: a cold colour becomes the colour of the same brightness on the look's
     ladder; reds, ambers, golds and greens and colours already on the ladder come back unchanged; a string, a dict,
     a tuple and a list keep their shape. The function is taken out of the file and RUN (no toolkit is imported).
     The in/out pair is two rungs of the ladder that can be told apart by light.
  3. The seven live apps whose accent family is cold (reminders, updater, clipboard: teal; backup, drop: azure;
     battery, netusage: jade) pass what the palette hands them through `on_glass`, and what comes out has no cold
     colour left. The real palette is imported for this (pure constants).
  4b. (Stage 1, cycle 1) ... nor as CAIRO FLOATS: module tuples and set_source_rgb(a) / add_color_stop arguments are read
      too. nyxus_stickies' drawn-button colours are RUN. Two named exceptions, both content: a note's paper and its ink.
  4. None of the fourteen files in scope types a cold or rose colour in a string VALUE any more. Two lines are named
     exceptions: the highlighter pens in Notepad and Stickies (the user's own marks on a page, not chrome).

The four retired apps (wallpaper studio, welcome, power menu, launcher) are not read: the owner excluded them.
Reads repo files; imports only nyxus_palette. No GTK, no display, nothing written."""
import ast, colorsys, importlib.util, io, pathlib, re, sys, tokenize

sys.dont_write_bytecode = True
repo = pathlib.Path(__file__).resolve().parent.parent
opt = repo / "opt/nyxus"
bad = 0
def ok(c, m):
    global bad
    print(("PASS " if c else "FAIL ") + m); bad += 0 if c else 1

# ---------------------------------------------------------------- what counts as a hue this look does not wear
# (the same measure tests/test_p1t1b_app_chrome.py holds the shared chrome to)
LADDER = [(0, 0, 0), (0x05, 0x04, 0x07), (0xC2, 0xBE, 0xC3), (0xF3, 0xEE, 0xF2), (255, 255, 255)]
def lin(c): c /= 255.0; return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4
def lum(rgb): return 0.2126 * lin(rgb[0]) + 0.7152 * lin(rgb[1]) + 0.0722 * lin(rgb[2])
def at(t):
    n = len(LADDER) - 1; x = max(0.0, min(1.0, t)) * n; i = min(n - 1, int(x)); f = x - i
    a, b = LADDER[i], LADDER[i + 1]
    return tuple(a[k] + (b[k] - a[k]) * f for k in range(3))
def on_ladder(y):
    lo, hi = 0.0, 1.0
    for _ in range(40):
        mid = (lo + hi) / 2
        if lum(at(mid)) < y: lo = mid
        else: hi = mid
    return tuple(int(round(v)) for v in at((lo + hi) / 2))
def off_look(rgb):
    r, g, b = rgb; mx, mn = max(rgb), min(rgb); ch = mx - mn
    if ch == 0: return False
    h, _l, s = colorsys.rgb_to_hls(r / 255.0, g / 255.0, b / 255.0); d = h * 360
    if not (165 <= d <= 345): return False
    if not (ch >= 2 if mx <= 40 else (ch >= 10 and s >= 0.08)): return False
    out = on_ladder(lum(rgb))
    return max(abs(out[k] - rgb[k]) for k in range(3)) > 2
HEX = re.compile(r"#([0-9a-fA-F]{6})(?![0-9a-fA-F])")
RGB = re.compile(r"rgba?\(\s*(\d{1,3})\s*,\s*(\d{1,3})\s*,\s*(\d{1,3})\s*(,\s*[0-9.]+\s*)?\)")
def colours(text):
    return [tuple(int(m.group(1)[i:i + 2], 16) for i in (0, 2, 4)) for m in HEX.finditer(text)] + \
           [tuple(int(m.group(i)) for i in (1, 2, 3)) for m in RGB.finditer(text)]
def hx(c): return "#%02x%02x%02x" % c
def contrast(a, b):
    la, lb = lum(a), lum(b); return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
ok(off_look((0x5c, 0xc6, 0xea)) and off_look((0x52, 0xa0, 0xea)) and off_look((0x46, 0xd2, 0xb7)) and off_look((0x89, 0x19, 0x55))
   and not off_look((0xff, 0x5c, 0x7a)) and not off_look((0xd8, 0xa4, 0x64)) and not off_look((0xc2, 0xbe, 0xc3)) and not off_look((0, 0, 0)),
   "self-check: the measure calls teal, azure, jade and plum-magenta cold, and leaves the red, the gold, the plum label and black alone")

def module_string(src, name):
    """The value of a module-level `NAME = "..."` string."""
    for node in ast.parse(src).body:
        if isinstance(node, ast.Assign) and any(isinstance(t, ast.Name) and t.id == name for t in node.targets):
            if isinstance(node.value, ast.Constant): return node.value.value
    return None
def rules(css):
    css = re.sub(r"/\*.*?\*/", "", css, flags=re.S); out = {}
    for sel, body in re.findall(r"([^{}]+)\{([^{}]*)\}", css):
        decl = {}
        for d in body.split(";"):
            if ":" in d: k, v = d.split(":", 1); decl[k.strip()] = " ".join(v.split())
        for s in sel.split(","): out.setdefault(" ".join(s.split()), {}).update(decl)
    return out

# ---------------------------------------------------------------- 1. the window's own controls
chrome = (opt / "nyxus_chrome.py").read_text(encoding="utf-8")
ctl = module_string(chrome, "CONTROLS_CSS")
step = module_string(chrome, "CONTROLS_PRIORITY_STEP")
ok(isinstance(ctl, str) and len(ctl) > 400, "nyxus_chrome: CONTROLS_CSS is a sheet of its own")
R = rules(ctl or "")
for sel in ("windowcontrols button", "button.titlebutton"):
    r = R.get(sel, {})
    ok(r.get("background-color") == "transparent" and r.get("background-image") == "none" and r.get("box-shadow") == "none"
       and r.get("border") == "1px solid transparent" and r.get("padding") == "0" and r.get("border-radius") == "999px",
       "controls: `%s` at rest has no body, no picture, no shadow, a clear border, no padding" % sel)
    img = R.get(sel + " image", {})
    ok(img.get("background-color") == "transparent" and img.get("background-image") == "none" and img.get("box-shadow") == "none",
       "controls: the glyph inside `%s` has no disc behind it" % sel)
    hov = R.get(sel + ":hover", {})
    ok(hov.get("background-color") == "transparent" and hov.get("background-image", "").startswith("radial-gradient(circle,")
       and hov.get("border-color") == "transparent" and hov.get("color") == "#ffffff",
       "controls: `%s` under the hand is a drawn disc (a round wash whatever the button's height), the glyph white" % sel)
    cl = R.get(sel + ".close:hover", {})
    ok("255, 92, 122" in cl.get("background-image", "") and cl.get("color") == "#ff5c7a" and cl.get("border-color") == "transparent",
       "controls: close under the hand is the look's red (`%s.close:hover`)" % sel)
for sel in ("windowcontrols button.close", "button.titlebutton.close"):
    r = R.get(sel, {}); bi = r.get("background-image", "")
    ok(bi.count("linear-gradient(45deg,") == 1 and bi.count("linear-gradient(135deg,") == 1 and r.get("background-size") == "11px 11px, 11px 11px"
       and r.get("background-repeat") == "no-repeat, no-repeat" and r.get("background-position") == "center, center"
       and R.get(sel + " image", {}).get("opacity") == "0",
       "controls: the close cross is drawn by the sheet (two diagonals in an 11 px square) and the theme's empty picture is hidden (`%s`)" % sel)
    for st in (":hover", ":active"):
        h = R.get(sel + st, {}); hb = h.get("background-image", "")
        ok(hb.count("linear-gradient(") == 2 and hb.count("radial-gradient(circle,") == 1 and h.get("background-size") == "11px 11px, 11px 11px, auto",
           "controls: `%s%s` keeps the cross over its disc (three layers, the disc at its own size)" % (sel, st))
rest = [c for s, r in R.items() if ":hover" not in s and ":active" not in s for c in colours(" ".join(r.values()))]
ok(rest and all(c in ((0xc2, 0xbe, 0xc3),) for c in rest), "controls: the only colour at rest is the plum label #c2bec3 (glyphs; the disabled one at 0.45)")
hov_d = [float(x) for x in re.findall(r"([0-9.]+)px\)", " ".join(r.get("background-image", "") for s, r in R.items() if ":hover" in s or ":active" in s))]
ok(hov_d and max(hov_d) <= 12.0, "controls: every drawn disc ends inside the 24 px the button is wide (largest radius %.1f px)" % (max(hov_d) if hov_d else -1))
ok(not any(off_look(c) for c in colours(ctl or "")), "controls: no cold or rose colour in the sheet")
m_inst = re.search(r"ctl\.load_from_data\(CONTROLS_CSS\.encode\(\"utf-8\"\)\).*?add_provider_for_display\(\s*disp, ctl,\s*Gtk\.STYLE_PROVIDER_PRIORITY_USER \+ CONTROLS_PRIORITY_STEP\)", chrome, re.S)
ok(m_inst is not None and "def _install_global_css" in chrome[:m_inst.start()] and "_CHROME_PROVIDER_INSTALLED = True" in chrome[m_inst.end():m_inst.end() + 700],
   "nyxus_chrome: the controls sheet is installed with the chrome, on its own rung (USER + CONTROLS_PRIORITY_STEP)")
others = {}
for f in sorted(opt.glob("nyxus_*.py")):
    if f.name == "nyxus_chrome.py": continue
    for n in re.findall(r"STYLE_PROVIDER_PRIORITY_USER\s*\+\s*(\d+)", "\n".join(l for l in f.read_text(encoding="utf-8", errors="replace").split("\n") if not l.lstrip().startswith("#"))):
        others[f.name] = max(others.get(f.name, 0), int(n))
ok(isinstance(step, int) and others.get("nyxus_glass.py") == 1 and step > max(others.values()),
   "the controls' rung (USER + %s) is above every rung another module loads a sheet on (highest: %s)" % (step, sorted(others.items(), key=lambda kv: -kv[1])[:3]))
old = rules(module_string(chrome, "CHROME_CSS") or "")
ok(old.get("windowcontrols button", {}).get("background-color") == "transparent", "nyxus_chrome: the first statement of the controls in CHROME_CSS is still there (apps without the glass sheet)")

# ---------------------------------------------------------------- 2. on_glass, taken out of the kit and run
kit = (opt / "nyxus_appkit.py").read_text(encoding="utf-8")
tree = ast.parse(kit); want = {"_GLASS_LADDER", "_GLASS_HEX", "_GLASS_RGB", "_glass_lum", "_glass_at", "_glass_rgb", "on_glass"}
parts = []
for node in tree.body:
    if isinstance(node, ast.FunctionDef) and node.name in want: parts.append(node)
    elif isinstance(node, ast.Assign) and any(isinstance(t, ast.Name) and t.id in want for t in node.targets): parts.append(node)
ns = {"re": re, "colorsys": colorsys}
got = {getattr(n, "name", None) or n.targets[0].id for n in parts}
if got != want:
    ok(False, "nyxus_appkit: on_glass and its parts are all there (missing: %s)" % sorted(want - got)); og = None
else:
    exec(compile(ast.Module(body=parts, type_ignores=[]), "nyxus_appkit.on_glass", "exec"), ns); og = ns["on_glass"]
    ok(True, "nyxus_appkit: on_glass and its six parts were taken out of the file and run here (no toolkit imported)")
if og:
    cold = ["#5cc6ea", "#0aa2d6", "#026282", "#52a0ea", "#064f95", "#01203e", "#46d2b7", "#0a9078", "#891955", "#cba0ff", "#7c70e0", "#020506"]
    outs = [og(c) for c in cold]
    ok(all(not off_look(colours(o)[0]) for o in outs) and all(o != c for o, c in zip(outs, cold)), "on_glass: twelve cold colours (teal, azure, jade, plum, violet, a cold near-black) all leave on the ladder")
    worst = max(abs(lum(colours(o)[0]) - lum(colours(c)[0])) for o, c in zip(outs, cold))
    ok(worst < 0.012, "on_glass: each keeps its brightness (largest change in relative luminance %.4f)" % worst)
    keep = ["#ff5c7a", "#ff7847", "#d8a464", "#9b621b", "#2cf597", "#c2bec3", "#f3eef2", "#050407", "#000000", "#ffffff", "#808080"]
    ok(all(og(c) == c for c in keep), "on_glass: red, magma, gold, green, the ladder's own rungs, black, white and a plain grey come back unchanged")
    ok(all(og(og(c)) == og(c) for c in cold), "on_glass: doing it twice changes nothing more")
    ok(og("rgba(10, 162, 214, 0.1)") == "rgba(153, 150, 154, 0.1)" and og("rgb(10,162,214)") == "rgb(153, 150, 154)" and og("1px solid #5cc6ea;") == "1px solid #bcb8bd;",
       "on_glass: an rgba() keeps its alpha, and a colour inside a longer string is changed in place")
    d = og({"family": "teal", "lit": "#5cc6ea", "n": 3, "ramp": ("#0aa2d6", "#d8a464"), "l": ["#52a0ea"]})
    ok(d == {"family": "teal", "lit": "#bcb8bd", "n": 3, "ramp": ("#99969a", "#d8a464"), "l": ["#9e9a9f"]} and og(None) is None and og(0.5) == 0.5,
       "on_glass: a dict, a tuple and a list keep their shape; names, numbers and None pass through")
pin, pout = module_string(kit, "PAIR_IN"), module_string(kit, "PAIR_OUT")
ok(pin == "#f3eef2" and pout == "#a9a5aa" and contrast(colours(pin)[0], colours(pout)[0]) >= 2.0,
   "nyxus_appkit: the in/out pair is the words and the hint tier (T-0185: the label is neutral and brighter now, too near the words), told apart by light (%.2f:1 between them)" % (contrast(colours(pin or "#000000")[0], colours(pout or "#000000")[0])))

# ---------------------------------------------------------------- 3. the cold-family apps pass the palette through it
spec = importlib.util.spec_from_file_location("nyxus_palette_t1c", opt / "nyxus_palette.py")
pal = importlib.util.module_from_spec(spec); spec.loader.exec_module(pal)
COLD_APPS = {"reminders": "teal", "updater": "teal", "clipboard": "teal", "backup": "azure", "drop": "azure", "battery": "jade", "netusage": "jade"}
for app, fam in COLD_APPS.items():
    src = (opt / ("nyxus_%s.py" % app)).read_text(encoding="utf-8")
    code = "\n".join(l for l in src.split("\n") if not l.lstrip().startswith("#"))
    binds = re.findall(r"^(\w+) = (\w+)\(\"%s\"\)\s*$" % app, code, re.M)
    wrapped = re.findall(r"^(\w+) = _on_glass\((?:app_accent|accent_depth)\(\"%s\"\)\)\s*$" % app, code, re.M)
    for raw in [n for n, _f in binds if n.endswith("_AS_HANDED")]:       # a ladder kept as handed, only to derive from, glass after
        if re.search(r"^(\w+) = _on_glass\(%s\)\s*$" % raw, code, re.M) and all(re.search(r"_on_glass\([^\n]*%s\[" % raw, l) for l in code.split("\n") if raw + "[" in l):
            wrapped.append(re.search(r"^(\w+) = _on_glass\(%s\)\s*$" % raw, code, re.M).group(1)); binds = [x for x in binds if x[0] != raw]
    ok(len(wrapped) >= 1 and not binds and re.search(r"try:\n    from nyxus_appkit import on_glass as _on_glass[^\n]*\nexcept Exception:[^\n]*\n    def _on_glass\(value\):\n        return value\n", src) is not None,
       "nyxus_%s: every ladder it takes for itself goes through on_glass (%s), and it still starts without the kit" % (app, ", ".join(wrapped) or "none"))
    lad = pal.accent_depth(app)
    ok(lad.get("family") == fam, "palette: %s is still handed the %s family (so the pass-through is what takes the hue out)" % (app, fam))
    if og:
        before = [c for v in lad.values() for c in colours(str(v))]; after = [c for v in og(lad).values() for c in colours(str(v))]
        ok(len(before) == len(after) >= 8 and sum(off_look(c) for c in before) >= 8 and not any(off_look(c) for c in after),
           "run: %s's ladder has %d cold colours as handed out, none after on_glass" % (app, sum(off_look(c) for c in before)))
drop = (opt / "nyxus_drop.py").read_text(encoding="utf-8")
ok("AZURE_IDENT = _on_glass(derive(_DEPTH_AS_HANDED[\"lit\"], 0.14, -0.12))" in drop and og is not None
   and pal.hue_delta(og(pal.derive(pal.accent_depth("drop")["lit"], 0.14, -0.12)), og(pal.accent_depth("drop"))["lit"]) <= pal.HUE_MIX_MAX_DEG
   and pal.hue_delta(pal.derive(og(pal.accent_depth("drop"))["lit"], 0.14, -0.12), og(pal.accent_depth("drop"))["lit"]) > pal.HUE_MIX_MAX_DEG,
   "run: nyxus_drop derives its identity rung from the ladder as handed and puts it on the glass after; that passes the palette's own hue check (deriving from the glass rung fails it and stopped the app)")
ok("_mixable(DEPTH[\"card\"], _on_glass(TEAL_GLOW)," in drop, "nyxus_drop: its start-up hue check compares glass with glass (a grey ladder against raw teal would stop the app)")

# ---------------------------------------------------------------- 4. no cold or rose literal typed in the files in scope
def string_values(src, skip_lines=()):
    doc = set()
    for node in ast.walk(ast.parse(src)):
        if isinstance(node, ast.Expr) and isinstance(node.value, ast.Constant) and isinstance(node.value.value, str):
            doc.add((node.value.lineno, node.value.col_offset))
    middle = getattr(tokenize, "FSTRING_MIDDLE", None); out = []
    for t in tokenize.generate_tokens(io.StringIO(src).readline):
        if t.start[0] in skip_lines: continue
        if (t.type == tokenize.STRING and t.start not in doc) or (middle is not None and t.type == middle):
            out.append(re.sub(r"/\*.*?\*/", "", t.string, flags=re.S))
    return "\n".join(out)
FILES = ["nyxus_chrome.py", "nyxus_appkit.py", "nyxus_reminders.py", "nyxus_notepad.py", "nyxus_doctor.py", "nyxus_updater.py",
         "nyxus_backup.py", "nyxus_battery.py", "nyxus_netusage.py", "nyxus-crash-report.py", "nyxus_drop.py", "nyxus_stickies.py", "nyxus_clipboard.py"]
PENS = {"nyxus_notepad.py": "_HP = {", "nyxus_stickies.py": "_hp = {"}       # highlighter pens: the user's marks, not chrome
total = 0
for name in FILES:
    src = (opt / name).read_text(encoding="utf-8"); skip = set()
    if name in PENS:
        lines = src.split("\n"); idx = [i for i, l in enumerate(lines) if PENS[name] in l]
        ok(len(idx) == 1, "%s: the highlighter pens' line is found once (it is the one named exception)" % name)
        for i in idx:
            j = i
            while "}" not in lines[j]: j += 1
            skip |= set(range(i + 1, j + 2))
            ok(any(off_look(c) for c in colours("\n".join(lines[i:j + 1]))) and j - i <= 3, "%s: the pens keep their own colours (pink / cyan are what a highlighter is)" % name)
    pool = {(0x55, 0x14, 0x4B)} if name in ("nyxus_chrome.py", "nyxus_glass.py") else set()      # P1-T7 cycle 2: the window's corner pools (see test_p1t7)
    pool |= {(0x34, 0x0E, 0x28), (0x70, 0x18, 0x48), (0x9D, 0x3A, 0x6F)}      # T-0218: the Control Board's wine, the owner's look of 2026-12-24: pool, line and graph (Theme.qml poolGlass, wineLine, wineGraph), and no other
    cols = colours(string_values(src, skip)); alien = sorted(set(hx(c) for c in cols if off_look(c) and c not in pool)); total += len(cols)
    ok(not alien, "opt/nyxus/%s: %d colour literals in its string values, none cold or rose (left: %s)" % (name, len(cols), alien[:8]))
ok(total >= 600, "the fourteen files were really read (%d colour literals looked at)" % total)
probe = 'X = "color: #5cc6ea;"\nY = f"border: 1px solid rgba(82, 160, 234, 0.5) {X}"\n# Z = "#0aa2d6"\n"""doc #0aa2d6"""\nW = "/* #0aa2d6 */ color: #ff5c7a;"\n'
pc = [hx(c) for c in colours(string_values(probe)) if off_look(c)]
ok(sorted(pc) == ["#52a0ea", "#5cc6ea"], "self-check: a planted teal in a string and an azure in an f-string are both caught; a comment, a docstring, a CSS comment and the red are not")

# ---------------------------------------------------------------- 4b. ... nor as cairo floats (Stage 1, cycle 1)
# The scan above reads strings (CSS, hex). A drawn app also types colours as FLOATS for cairo: a module tuple such as
# INK = (0.78, 0.80, 0.84), or set_source_rgba(0.66, 0.68, 0.80, a). Cycle 1 left five of those cold in nyxus_stickies.py
# and this test could not see them. Every tuple / list of 3 or 4 numbers in 0..1 (at least one a real fraction) and
# the colour arguments of cairo's set_source_rgb(a) / add_color_stop_rgb(a) are read with the same measure.
# Not a colour: the numbers a `for` loops over. Named exceptions (content, not chrome), both in nyxus_stickies.py:
# NOTE_COLORS (the paper a note is made of: the user picks pink, blue, purple) and text_color (the ink on that paper).
def _num(n): return isinstance(n, ast.Constant) and isinstance(n.value, (int, float)) and not isinstance(n.value, bool) and 0 <= n.value <= 1
CAIRO_CALLS = ("set_source_rgb", "set_source_rgba", "add_color_stop_rgb", "add_color_stop_rgba")
def float_colours(src):
    """[(line, (r, g, b) as 0..255, the names it is assigned to)]"""
    tree = ast.parse(src); out = []; loops = set()
    for node in ast.walk(tree):
        for ch in ast.iter_child_nodes(node): ch._up = node
        if isinstance(node, (ast.For, ast.comprehension)): loops.add(id(node.iter))
    for node in ast.walk(tree):
        els = None
        if isinstance(node, (ast.Tuple, ast.List)) and len(node.elts) in (3, 4) and id(node) not in loops:
            els = node.elts[:3]
            if not (all(_num(e) for e in els) and any(isinstance(e.value, float) and e.value not in (0.0, 1.0) for e in els)): continue
        elif isinstance(node, ast.Call) and isinstance(node.func, ast.Attribute) and node.func.attr in CAIRO_CALLS:
            els = node.args[1:4] if node.func.attr.startswith("add_color_stop") else node.args[:3]
            if not (len(els) == 3 and all(_num(e) for e in els)): continue
        else: continue
        names = []; up = node
        while getattr(up, "_up", None) is not None:
            up = up._up
            if isinstance(up, ast.Assign): names += [t.id for t in up.targets if isinstance(t, ast.Name)]
        out.append((node.lineno, tuple(int(round(e.value * 255)) for e in els), names))
    return out
FLOAT_OK = {"nyxus_stickies.py": ("NOTE_COLORS", "text_color")}
ftotal = 0
for name in FILES:
    src = (opt / name).read_text(encoding="utf-8"); fc = float_colours(src); ftotal += len(fc)
    keep = FLOAT_OK.get(name, ())
    cold = sorted(set("%s (line %d)" % (hx(c), l) for l, c, names in fc if off_look(c) and not any(n in keep for n in names)))
    ok(not cold, "opt/nyxus/%s: %d colours typed as cairo floats, none cold or rose (left: %s)" % (name, len(fc), cold[:8]))
st_fc = float_colours((opt / "nyxus_stickies.py").read_text(encoding="utf-8"))
paper = [c for _l, c, names in st_fc if "NOTE_COLORS" in names]; ink = [c for _l, c, names in st_fc if "text_color" in names]
ok(len(paper) == 14 and any(off_look(c) for c in paper) and len(ink) == 2 and len(set(ink)) == 1,
   "nyxus_stickies: the two named exceptions are what they say: 7 papers with their shadows (pink, blue and purple paper are cold; they are paper), and one ink on paper")
ok(ftotal >= 55 and len(st_fc) >= 30, "the float colours were really read (%d in the fourteen files, %d in nyxus_stickies)" % (ftotal, len(st_fc)))
st = (opt / "nyxus_stickies.py").read_text(encoding="utf-8")
ns = {}
exec(compile(ast.Module(body=[n for n in ast.parse(st).body if isinstance(n, ast.Assign) and any(isinstance(t, ast.Name) and t.id in ("NEON_GREEN", "INK_DIM", "DANGER_RED", "NEON_PINK", "BG_DEEP") for t in n.targets)], type_ignores=[]), "stickies-consts", "exec"), ns)
as255 = lambda t: tuple(int(round(v * 255)) for v in t)
ok(as255(ns["NEON_GREEN"]) == as255(ns["INK_DIM"]) == (207, 203, 207) and as255(ns["DANGER_RED"]) == (240, 235, 239) and as255(ns["NEON_PINK"]) == (255, 255, 255),
   "run: nyxus_stickies' drawn-button colours are the glass's light grey #cfcbcf and off-white #f0ebef (they were the cool #c8ccd6 and #e8edf5)")
OLD = {"NEON_GREEN": (200, 204, 214), "DANGER_RED": (232, 237, 245)}
ok(all(abs(lum(as255(ns[k])) - lum(v)) < 0.02 and off_look(v) and not off_look(as255(ns[k])) for k, v in OLD.items()),
   "run: each is as bright as the cool colour it replaces (within 0.02 of its luminance), so the buttons read as before")
fprobe = ("import cairo\nA = (0.784, 0.800, 0.839)\nB = [0.66, 0.68, 0.80, 0.5]\nfor frac in (0.0, 0.5, 1.0): pass\nG = (0.5, 0.5, 0.5)\nR = (1.0, 0.36, 0.48)\nN = (0, 0, 1)\n"
          "def d(cr, g):\n    cr.set_source_rgba(0.94, 0.92, 0.97, 0.9)\n    cr.set_source_rgb(0, 0.5, 1)\n    g.add_color_stop_rgba(0.5, 0.10, 0.60, 0.90, 1)\n    cr.set_source_rgba(0.945, 0.922, 0.941, 1)\n"
          "NOTE_COLORS = [{'rgb': (0.55, 0.83, 1.00)}]\n")
fp = float_colours(fprobe); fcold = sorted(l for l, c, names in fp if off_look(c) and "NOTE_COLORS" not in names)
ok(fcold == [2, 3, 9, 10, 11] and len(fp) == 9,
   "self-check: a planted cool grey tuple, a cool list, and cold set_source_rgba / set_source_rgb / add_color_stop_rgba arguments are all caught; a loop's fractions, a neutral grey, the red, whole numbers, the glass's off-white and a note's paper are not")
RETIRED = ("nyxus_wallpaper_studio.py", "nyxus_welcome.py", "nyxus_powermenu.py", "nyxus_launcher.py")
ok(not any(r in FILES for r in RETIRED), "the four retired apps are not part of this check (owner: skip them)")

print("test_p1t1c_live_chrome: %s" % ("PASS" if not bad else "FAIL (%d)" % bad))
sys.exit(1 if bad else 0)
