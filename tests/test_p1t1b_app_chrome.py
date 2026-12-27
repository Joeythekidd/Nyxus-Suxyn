#!/usr/bin/env python3
"""P1-T1b: the Python apps' chrome is white-only, Black from the Glass (owner ruling, 2026-12-18). Holds five things:

  1. opt/nyxus/nyxus_chrome.py, nyxus_glass.py and nyxus_settings_kit.py type no cold (teal / cyan / steel blue /
     indigo / violet) or rose colour in any string VALUE any more: every literal sits on the look's own ladder
     (black -> Onyx -> the plum label -> the words -> white) or is a red / amber / green that carries meaning.
     Python comments, docstrings and CSS comments are history and are not read.
  2. The chrome rules in those modules no longer take the palette's accent names (PLUM, ORCHID, the mark, the sweep),
     and the colours they DRAW with (cairo floats) are the words and their greys.
  3. skel/nyxus/nyxus_palette.py, the twin a new machine is given, is on the glass ladder; and once
     opt/nyxus/nyxus_palette.py is too (P1-T1), every public value of the two is the same.
  4. gtk-3.0/look-override.css and gtk-4.0/look-override.css ship the Glass default, not ICE cyan: their rules are
     exactly the glass payload; and where Prefs.applyHyprLook has a glass arm, exactly what that arm writes.
  5. scripts/check-theme-switch.py holds the placeholders to that, and no longer asks for the ICE ones.

Items 3 and 4 depend on P1-T1 (T-0011) for their second half. Where this tree does not have it yet the line says
NOTE, not PASS: it is not a check that ran.

Reads repo files only. Imports only the two palette files (pure constants). No GTK, no display, nothing written."""
import ast, colorsys, importlib.util, io, pathlib, re, sys, tokenize

sys.dont_write_bytecode = True
repo = pathlib.Path(__file__).resolve().parent.parent
bad = 0
def ok(c, m):
    global bad
    print(("PASS " if c else "FAIL ") + m); bad += 0 if c else 1
def note(m): print("NOTE " + m)

# ---------------------------------------------------------------- what counts as a hue this look does not wear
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
    """True for a cold or rose colour that is not already a rung of the ladder (reds, ambers, greens: never)."""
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

# ---------------------------------------------------------------- 1. no cold or rose literal in a string value
def string_values(src):
    """The text of every string VALUE in a module (f-string pieces included), docstrings and CSS comments left out."""
    doc = set()
    for node in ast.walk(ast.parse(src)):
        if isinstance(node, ast.Expr) and isinstance(node.value, ast.Constant) and isinstance(node.value.value, str):
            doc.add((node.value.lineno, node.value.col_offset))
    middle = getattr(tokenize, "FSTRING_MIDDLE", None)
    out = []
    for t in tokenize.generate_tokens(io.StringIO(src).readline):
        if (t.type == tokenize.STRING and t.start not in doc) or (middle is not None and t.type == middle):
            out.append(re.sub(r"/\*.*?\*/", "", t.string, flags=re.S))
    return "\n".join(out)

MODS = ("nyxus_chrome", "nyxus_glass", "nyxus_settings_kit")
MIN = {"nyxus_chrome": 300, "nyxus_glass": 80, "nyxus_settings_kit": 3}      # a floor each, so an empty read cannot pass
src = {m: (repo / "opt/nyxus" / (m + ".py")).read_text(encoding="utf-8") for m in MODS}
for m in MODS:
    # P1-T7 cycle 2: the window's two corner pools are the shell glass's own plum, #55144B (nyxus_palette BLEED_A / BLEED_C);
    # it is the one hue these two modules may write, and tests/test_p1t7_velvet_bodies.py holds where and how strong
    pool = {(0x55, 0x14, 0x4B)} if m in ("nyxus_chrome", "nyxus_glass") else set()
    # T-0218: and the Control Board's wine, the owner's look of 2026-12-24: pool, line and graph (Theme.qml poolGlass,
    # wineLine, wineGraph), typed in nyxus_glass alone, and no other
    pool |= {(0x34, 0x0E, 0x28), (0x70, 0x18, 0x48), (0x9D, 0x3A, 0x6F)} if m == "nyxus_glass" else set()
    vals = string_values(src[m]); cols = colours(vals); alien = sorted(set(hx(c) for c in cols if off_look(c) and c not in pool))
    ok(len(cols) >= MIN[m] and not alien,
       "opt/nyxus/%s.py: %d colour literals in its string values, none cold or rose (left: %s)" % (m, len(cols), alien[:8]))

# ---------------------------------------------------------------- 2. the chrome rules do not take the accent names
glass, kit, chrome = src["nyxus_glass"], src["nyxus_settings_kit"], src["nyxus_chrome"]
ACCENTS = {"PLUM", "ORCHID", "INDIGO", "VIOLET", "MARK", "MARK_SOFT", "ACCENT_PRIMARY"}
def interpolated(text):
    """The accent names a module puts INTO a string: every Name inside an f-string's {...} slot (so `{PLUM}` and
    `{_rgba(PLUM, 0.16)}` both count), by exact name (INDIGO_GLOW, RAMP_INDIGO_UI are other names). Read from the
    syntax tree: since Python 3.12 the tokenizer hands an f-string's slots out as ordinary code tokens, so a check
    made on string tokens alone never sees them. Plus `{PLUM}` written in a plain string for a later .format()."""
    found = []
    for node in ast.walk(ast.parse(text)):
        if isinstance(node, ast.JoinedStr):
            for part in node.values:
                if isinstance(part, ast.FormattedValue):
                    found += [(n.id, n.lineno) for n in ast.walk(part) if isinstance(n, ast.Name) and n.id in ACCENTS]
        elif isinstance(node, ast.Constant) and isinstance(node.value, str):
            found += [(m.group(1), node.lineno) for m in re.finditer(r"(?<!\{)\{(?:\w+\()?(%s)\b" % "|".join(sorted(ACCENTS)), re.sub(r"/\*.*?\*/", "", node.value, flags=re.S))]
    return sorted(set(found))
for m in MODS:
    hit = interpolated(src[m])
    ok(not hit, "opt/nyxus/%s.py: no string interpolates PLUM, ORCHID, INDIGO, VIOLET or the mark (found: %s)" % (m, ["%s@%d" % h for h in hit][:6]))
# the check above has to be able to fail: plant each form in a copy of the source and see it caught
probe = {"{PLUM}": 'X = f".purplefg {{ color: {PLUM}; }}"', "{_rgba(PLUM, 0.16)}": 'X = f"a {{ b: {_rgba(PLUM, 0.16)}; }}"',
         "{MARK_SOFT}": 'X = f"c {{ d: {MARK_SOFT}; }}"', "{ACCENT_PRIMARY} in alpha()": 'X = f"e {{ f: alpha({ACCENT_PRIMARY}, 0.30); }}"',
         ".format() template": 'X = ".g {{ color: {ORCHID}; }}".format(ORCHID=1)'}
caught = {k: bool(interpolated(glass + "\n" + v + "\n")) for k, v in probe.items()}
clean = not interpolated('X = f"{INDIGO_GLOW} {RAMP_INDIGO_UI[0]} {WHITE_OFF}"\nY = "/* {PLUM} in a CSS comment */"\n')
ok(all(caught.values()) and clean, "that check catches a planted accent in every form (%s) and does not trip on INDIGO_GLOW, RAMP_INDIGO_UI or a comment"
   % ", ".join("%s: %s" % (k, "caught" if v else "MISSED") for k, v in caught.items()))
ok(re.search(r"\.nyx-section, \.section-head, \.grouphead \{\{\s*color: #c2bec3;", glass) is not None
   and re.search(r"\.pill\.on, \.chip\.on, \.tag \{\{\s*background-color: rgba\(194, 190, 195, 0\.16\);\s*box-shadow: inset 0 1px 0 rgba\(243, 238, 242, 0\.24\);\s*color: \{WHITE_OFF\};", glass) is not None,
   "nyxus_glass: a section head wears the label tone and a lit chip the words' white (were plum and orchid)")
ok('RAMP_INDIGO_UI = (INDIGO_GLOW, INDIGO_BODY, "#343336")' in glass,
   "nyxus_glass: the .accent-purple ramp ends on a neutral, not on the palette's indigo")
imp = re.search(r"^from nyxus_palette import \((.*?)\)", re.sub(r"#.*", "", kit), re.S | re.M)      # comments out first: they hold brackets
names = set(re.findall(r"\b[A-Za-z_][A-Za-z0-9_]*\b", imp.group(1))) if imp else set()
ok(imp is not None and not ({"SWEEP", "MARK_SOFT", "ACCENT_PRIMARY"} & names) and {"GREEN_OK", "LOAD_BUSY", "RED_SOFT"} <= names,
   "nyxus_settings_kit: imports the three meanings (green, amber, red) and no longer the sweep or the mark")
ok(re.search(r'"ok":\s+GREEN_OK,\s*"info":\s+GREY_LIGHT,\s*"warn":\s+LOAD_BUSY,\s*"danger":\s+RED_SOFT,', kit) is not None
   and "self.KINDS.get(kind, GREY_LIGHT)" in kit,
   "nyxus_settings_kit: a badge is green / amber / red only when it means ok / warn / danger; info and unknown are grey")
ok(re.search(r"button\.nyx-kit-card\.selected \{\{\s*border-color: \{WHITE_PURE\};", kit) is not None and "alpha(#c2bec3, 0.30)" in kit,
   "nyxus_settings_kit: a selected card's ring is the one light; the number chip's fill is the label tone")
def floats(name, text):
    m = re.search(r"^%s\s*=\s*\(([0-9.]+),\s*([0-9.]+),\s*([0-9.]+)\)" % name, text, re.M)
    return tuple(int(round(float(m.group(i)) * 255)) for i in (1, 2, 3)) if m else None
dm = {n: floats(n, chrome) for n in ("DM_OFFWHITE", "DM_GREY_LIGHT", "DM_GREY_MID", "DM_GREY_TERT")}
ok(all(v is not None and not off_look(v) for v in dm.values()) and dm["DM_OFFWHITE"] == (0xF3, 0xEE, 0xF2),
   "nyxus_chrome: the colours it draws with (DM_*) are the words #f3eef2 and neutral greys (%s)" % ", ".join(hx(v) for v in dm.values() if v))
ok("add_color_stop_rgba(0.00, 1.0, 0.0, 1.0" not in chrome and "(0.93, 0.95, 1.0)" not in kit and "0.66, 0.69, 0.80" not in kit,
   "nyxus_chrome / nyxus_settings_kit: no magenta bloom and no blue-white drawn colour left")

# ---------------------------------------------------------------- 3. the skel twin
def load(tag, path):
    spec = importlib.util.spec_from_file_location("p1t1b_" + tag, path); m = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(m); return m
def values(m): return {k: v for k, v in vars(m).items() if k.isupper() and isinstance(v, (str, int, float, tuple, dict, list, frozenset, set))}
opt, skel = values(load("opt", repo / "opt/nyxus/nyxus_palette.py")), values(load("skel", repo / "skel/nyxus/nyxus_palette.py"))
ok(skel.get("WHITE_OFF") == "#f3eef2" and skel.get("VOID") == "#050407" and len(skel) > 100,
   "skel/nyxus/nyxus_palette.py: the words are #f3eef2 and the void is Onyx #050407 (%d public values)" % len(skel))
struct = [k for k, v in skel.items() if isinstance(v, str) and re.fullmatch(r"#[0-9a-fA-F]{6}", v)
          and k.split("_")[0] in ("WHITE", "GREY", "VOID", "SURFACE", "ELEVATED", "HUD", "PANEL", "SHELF", "SEAM", "CARD", "HAIRLINE")]
# (EDGE_HOVER / EDGE_ACTIVE / EDGE_FOCUS are the palette's STATE colours, which P1-T1 left as they were: not read here)
cold = sorted(k for k in struct if off_look(tuple(int(skel[k][i:i + 2], 16) for i in (1, 3, 5))))
ok(len(struct) >= 8 and not cold, "skel palette: its %d ground / word / seam hex constants carry no cold or rose hue (left: %s)" % (len(struct), cold[:6]))
diff = sorted(k for k in set(opt) | set(skel) if opt.get(k) != skel.get(k))
if opt.get("WHITE_OFF") == "#f3eef2":
    ok(not diff, "skel palette = opt palette: all %d public values the same (differ: %s)" % (len(opt), diff[:8]))
else:
    note("opt/nyxus/nyxus_palette.py is not on the glass ladder in this tree (P1-T1 / T-0011 not merged): the twin runs AHEAD "
         "of it on %d values and the equality check did not run" % len(diff))

# ---------------------------------------------------------------- 4. the shipped placeholders
G3 = ("@define-color accent_color #FFFFFF;\n@define-color accent_bg_color #0E0C11;\n@define-color accent_fg_color #F3EEF2;\n"
      "@define-color theme_selected_bg_color rgba(194, 190, 195, 0.22);")
G4 = ":root { --accent-color: #FFFFFF; --accent-bg-color: #0E0C11; --accent-fg-color: #F3EEF2; }\n" + G3
prefs = (repo / "quickshell/Prefs.qml").read_text(encoding="utf-8")
a3 = re.search(r'const glassGtk3Css = "((?:[^"\\]|\\.)*)";', prefs)
a4 = re.search(r'const glassGtk4Css = "((?:[^"\\]|\\.)*)" \+ glassGtk3Css;', prefs)
for v, want in (("3", G3), ("4", G4)):
    text = (repo / ("gtk-%s.0/look-override.css" % v)).read_text(encoding="utf-8")
    rules = re.sub(r"/\*.*?\*/", "", text, flags=re.S).strip()
    ok(rules == want, "gtk-%s.0/look-override.css: its rules are exactly the Glass default (white light, Jet fill, soft-white words)" % v)
    ok(not any(h in rules.lower() for h in ("#7fe8ff", "#040b0e", "#274b7a", "#020506")) and ((":root" in rules) == (v == "4")),
       "gtk-%s.0/look-override.css: no ICE value left, and :root variables %s" % (v, "present (GTK 4)" if v == "4" else "absent (GTK 3 cannot parse them)"))
    if a3 and a4:
        arm = a3.group(1).replace("\\n", "\n"); arm = arm if v == "3" else a4.group(1).replace("\\n", "\n") + arm
        ok(arm == rules, "gtk-%s.0/look-override.css is what Prefs.applyHyprLook's glass arm writes: the first shell start changes nothing" % v)
    else:
        note("quickshell/Prefs.qml has no glass arm in this tree (P1-T1 / T-0011 not merged): gtk-%s.0 placeholder not compared with it" % v)

# ---------------------------------------------------------------- 5. the gate holds them to it
gate = (repo / "scripts/check-theme-switch.py").read_text(encoding="utf-8")
ok("GLASS_GTK3" in gate and "GLASS_GTK4" in gate and "ships the Glass default placeholder" in gate
   and "ships the ICE default placeholder" not in gate and "glass_payloads(prefs)" in gate,
   "scripts/check-theme-switch.py: holds the placeholders to the Glass default and to Prefs' glass arm, no longer to ICE")
ok(all(s in gate for s in ('ICE["accent"], ICE["surface"], ICE["selected"],', 'MAGMA["accent"], MAGMA["ground"]', "fake HOME flip wrote ICE and MAGMA GTK payloads")),
   "scripts/check-theme-switch.py: the ICE / MAGMA switch checks themselves are as they were")

print("test_p1t1b_app_chrome: %s" % ("PASS" if not bad else "FAIL (%d)" % bad))
sys.exit(1 if bad else 0)
