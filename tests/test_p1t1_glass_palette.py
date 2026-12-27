#!/usr/bin/env python3
"""P1-T1: ONE palette outside the shell. Holds four things to Theme.qml's own "black from the glass" tokens:

  1. Prefs.applyHyprLook()'s glass arm (GTK accent + the window edge) uses only those tokens, runs under the same
     condition as Theme.mxBleed, and its edge is the one BorderPulse draws at rest.
  2. The NYXUS-GLASS-LAYER in gtk-3.0/gtk.css and gtk-4.0/gtk.css: present once, before the look-override import,
     the same in both toolkits, and every colour in it is one of the tokens.
  3. The rest of both sheets carries no cold (teal / cyan / steel blue / indigo / violet) or rose hue any more:
     every literal outside comments and the two generated blocks sits on the look's own ladder
     (black -> Onyx -> the plum label -> the words -> white), or is a red / amber / green that carries meaning.
  4. The structural constants of opt/nyxus/nyxus_palette.py (grounds, words, chrome, seams, the glass material) sit on
     that same ladder; its accent, state, terminal and forbidden tables are left alone and still there.

Reads repo files only. No GTK, no display, nothing written."""
import colorsys, pathlib, re, sys

repo = pathlib.Path(__file__).resolve().parent.parent
bad = 0
def ok(c, m):
    global bad
    print(("PASS " if c else "FAIL ") + m); bad += 0 if c else 1

# T-0209: a token's high-contrast value stands before its usual one (`highContrast ? strong : usual`); the usual one is read here
theme = re.sub(r'highContrast \? (?:"[^"]*"|[\w.]+|Qt\.rgba\([^)]*\)|\[[^\]]*\]) : ', "", (repo / "quickshell/Theme.qml").read_text(encoding="utf-8"))
prefs = (repo / "quickshell/Prefs.qml").read_text(encoding="utf-8")
pulse = (repo / "quickshell/BorderPulse.qml").read_text(encoding="utf-8")

# ---------------------------------------------------------------- the tokens, from Theme.qml itself
def tok(name):
    m = re.search(r"readonly property color\s+%s:\s*(.+?)\s*(?://.*)?$" % re.escape(name), theme, re.M)
    if not m: raise SystemExit("FAIL Theme.qml has no colour token " + name)
    v = m.group(1).strip()
    on = re.fullmatch(r'[A-Za-z0-9_]+ \? ("#[0-9A-Fa-f]{6}") : .+', v)   # `look ? ON : off`: the value with the look on
    if on: v = on.group(1)
    h = re.fullmatch(r'"#([0-9A-Fa-f]{6})"', v)
    if h: return tuple(int(h.group(1)[i:i + 2], 16) for i in (0, 2, 4))
    q = re.fullmatch(r"Qt\.rgba\(([^,]+),([^,]+),([^,]+),([^)]+)\)", v)
    if q: return tuple(int(eval(x, {"__builtins__": {}}) * 255 + 0.5) for x in q.groups()[:3])
    if re.fullmatch(r"[A-Za-z0-9_]+", v): return tok(v)          # an alias (swaW: mbW)
    raise SystemExit("FAIL cannot read Theme.qml token %s = %s" % (name, v))
W, T1, T2, T3 = tok("swaW"), tok("swaT1"), tok("swaT2"), tok("swaT3")
ONYX, JET, PLUM, BAD = tok("swaOnyx"), tok("swaJet"), tok("glassRichPlum"), tok("lmBad")
# P1-T7 cycle 2 (12-18, the owner: keep the glass, show its plum in the corners a bit more). Theme.glassRichPlum is the
# corner pools' peak and went a quarter brighter (#150613). The GTK sheets' window GROUND is what it was (#11040F): it is
# held here by its own value now, no longer by the token. POOL is the one plum the corner pools outside the shell are
# written in (both sheets, the Python palette, nyxus_chrome): the same hue as the ground, five times as bright.
GROUND, POOL = (0x11, 0x04, 0x0F), (0x55, 0x14, 0x4B)
WARN = (0xD8, 0xA4, 0x64)        # the sheets' own warning amber (gtk.css `warning_color`): a meaning, kept, never the light
BLACK = (0, 0, 0)
hx = lambda c: "#%02X%02X%02X" % c
ok((hx(W), hx(T1), hx(T2), hx(T3), hx(ONYX), hx(JET), hx(PLUM), hx(BAD)) ==
   ("#FFFFFF", "#F3EEF2", "#C2BEC3", "#A9A5AA", "#050407", "#0E0C11", "#11040F", "#FF5C7A"),      # T-0181 (12-23): the corner pools' peak is the owner's pick of 12-12 again
   "Theme.qml tokens read: light %s, words %s / %s / %s, Onyx %s, Jet %s, plum glass %s, bad %s"
   % tuple(hx(c) for c in (W, T1, T2, T3, ONYX, JET, PLUM, BAD)))

HEX = re.compile(r"#([0-9a-fA-F]{6})\b")
RGB = re.compile(r"rgba?\(\s*(\d{1,3})\s*,\s*(\d{1,3})\s*,\s*(\d{1,3})\s*(?:,\s*[0-9.]+\s*)?\)")
def colours(text):
    out = [tuple(int(m.group(1)[i:i + 2], 16) for i in (0, 2, 4)) for m in HEX.finditer(text)]
    return out + [tuple(int(m.group(i)) for i in (1, 2, 3)) for m in RGB.finditer(text)]

# ---------------------------------------------------------------- 1. Prefs.applyHyprLook's glass arm
def js_const(name):
    m = re.search(r'const %s = ((?:"(?:[^"\\]|\\.)*"\s*\+?\s*|[A-Za-z0-9_]+\s*\+?\s*)+);' % re.escape(name), prefs)
    if not m: raise SystemExit("FAIL Prefs.qml has no const " + name)
    out = ""
    for part in re.finditer(r'"((?:[^"\\]|\\.)*)"|([A-Za-z0-9_]+)', m.group(1)):
        out += part.group(1).encode().decode("unicode_escape") if part.group(1) is not None else js_const(part.group(2))
    return out
g3, g4, edge, edge_off = (js_const(n) for n in ("glassGtk3Css", "glassGtk4Css", "glassEdge", "glassEdgeOff"))
ok(set(colours(g3)) <= {W, T1, T2, JET} and len(colours(g3)) == 4, "glass GTK 3 payload uses only the light, the words, the label and Jet")
ok(g4.endswith(g3) and g4.startswith(":root {") and set(colours(g4)) <= {W, T1, T2, JET}, "glass GTK 4 payload = :root variables + the GTK 3 payload")
ok("--accent-color: %s;" % hx(W) in g4 and "--accent-bg-color: %s;" % hx(JET) in g4 and "--accent-fg-color: %s;" % hx(T1) in g4,
   "glass GTK 4 payload sets all three accent variables (the fill too: GTK 4.16+ reads --accent-bg-color, not @define-color)")
ok(":root" not in g3, "glass GTK 3 payload has no GTK4-only :root variables")
ok("accent_color " + hx(W) in g3 and "accent_bg_color " + hx(JET) in g3 and "accent_fg_color " + hx(T1) in g3
   and "theme_selected_bg_color rgba(%d, %d, %d, 0.22)" % T2 in g3, "glass accent: white light on Jet, the words on it, a plum-label selection")
ok("const glass = !magma && prefs.themeMaster && prefs.themeBleed && !prefs.highContrast;" in prefs
   and re.search(r"readonly property bool\s+mxBleed:\s+mx && \(highContrast \|\| Prefs\.themeBleed\)", theme) is not None
   and re.search(r"readonly property bool\s+mx:\s+Prefs\.themeMaster \|\| highContrast", theme) is not None
   and re.search(r"readonly property bool highContrast: Prefs\.highContrast", theme) is not None
   and "const strong = !magma && prefs.highContrast;" in prefs,
   "the glass arm runs under the same condition as Theme.mxBleed, and high contrast (the same look, stronger: T-0209) has an arm of its own")
ok(all(("strong ? %s : magma ? %s : glass ? %s :" % p) in prefs for p in (("strongGtk3Css", "magmaGtk3Css", "glassGtk3Css"), ("strongGtk4Css", "magmaGtk4Css", "glassGtk4Css"))),
   "high contrast (never on MAGMA), then MAGMA, then glass, then rose / ICE as before")
for h in ("onThemeMasterChanged", "onThemeBleedChanged", "onHighContrastChanged"):
    ok(re.search(r"%s: if \(prefs\.lookWriter\) prefs\.applyHyprLook\(\)" % h, prefs) is not None, "the look is re-applied " + h)
stops = re.findall(r"rgba\(([0-9a-f]{8})\)", edge); off = re.findall(r"rgba\(([0-9a-f]{8})\)", edge_off)
# T-0180 (12-23, the owner: no purple round the windows): the focused edge is the one light fading into Onyx again (it ran into velvet plum from P1-T7, 12-18)
ok(len(stops) == 3 and stops[0][:6] == "ffffff" and stops[1] == "ffffff1a" and stops[2] == "050407ff" and edge.endswith(" 45deg"),
   "the focused edge is the one light fading into Onyx")
ok('"rgba(ffffff1a)", "rgba(050407ff)"]' in pulse and "cVelvet" not in pulse and 0.62 <= int(stops[0][6:], 16) / 255.0 <= 1.0,
   "... the same stops BorderPulse writes under this look, at a resting strength inside its range")
ok(('const inBleed = "%s";' % edge_off.replace(" 135deg", "")) in pulse and len(off) == 2 and all(s[:6] == "050407" for s in off),
   "the unfocused edge is BorderPulse's own (Onyx)")
ok('"#7fe8ff"' not in g3 and all(s in prefs for s in ("#7fe8ff", "#040b0e", "#274b7a", "#ff4500", "rgba(4f7fa6a6)")),
   "the ICE and MAGMA arms are still in Prefs.qml, untouched")

# ---------------------------------------------------------------- 2. the glass layer in both sheets
B, E, IMP = "NYXUS-GLASS-LAYER-BEGIN", "NYXUS-GLASS-LAYER-END", '@import url("look-override.css");'
sheets = {v: (repo / ("gtk-%s.0/gtk.css" % v)).read_text(encoding="utf-8") for v in ("3", "4")}
layers, shared = {}, {}
G4 = re.compile(r"/\* gtk4-only-begin.*?/\* gtk4-only-end \*/\n", re.S)
for v, css in sheets.items():
    one = css.count(B) == 1 and css.count(E) == 1 and css.count(IMP) == 1
    ok(one and css.index(B) < css.index(E) < css.index(IMP) and css.rstrip().endswith(IMP),
       "gtk-%s.0/gtk.css: one glass layer, and it sits last but for the look-override import" % v)
    if not one: continue
    block = css[css.index(B):css.index(E)]
    body = block[block.index("*/") + 2:]                         # after the layer's own header comment
    layers[v] = body
    # what the two toolkits must share: GTK 4 alone has the :root variables and the keyboard-only :focus-visible
    # (compared as rules, comments out: the comments name both toolkits' states)
    shared[v] = re.sub(r"/\*.*?\*/", "", G4.sub("", body), flags=re.S).replace(":focus-visible", ":focus")
    allowed = {W, T1, T2, T3, ONYX, JET, GROUND, POOL, BAD, WARN, BLACK}
    alien = sorted(set(colours(body)) - allowed)
    ok(not alien and len(colours(body)) > 150, "gtk-%s.0 glass layer: %d colours, every one a Theme.qml token or the warning amber (aliens: %s)" % (v, len(colours(body)), alien))
    ok("@define-color window_bg_color %s;" % hx(GROUND) in body and "@define-color view_bg_color %s;" % hx(ONYX) in body
       and "@define-color headerbar_bg_color %s;" % hx(JET) in body and "@define-color accent_color %s;" % hx(W) in body
       and "@define-color error_color %s;" % hx(BAD) in body,
       "gtk-%s.0 glass layer: plum glass window, Onyx wells, Jet header, white light, the look's red for an error" % v)
    # -- cycle 2 (Stage 1 VER-0009): five things the first cut got wrong
    plain = re.sub(r"/\*.*?\*/", "", body, flags=re.S)
    def rule(sel):                                               # the declarations of the rule whose selector list is exactly `sel`
        m = re.search(r"(?:^|\})\s*%s\s*\{([^}]*)\}" % re.escape(sel), plain)
        return m.group(1) if m else ""
    ok("@define-color warning_color #d8a464;" in body and "warning_color #FFFFFF" not in body
       and re.search(r"infobar\.warning[^{]*\{ box-shadow: inset 3px 0 0 #d8a464;", css) is not None,
       "gtk-%s.0: a warning keeps its amber (named colour and the infobar stripe), it is not the light" % v)
    ok(all("background-image: none" in rule(sel) for sel in ("window.background, .background",
            "menu, .menu, .context-menu, popover > contents, popover.menu > contents", "tooltip, tooltip.background")),
       "gtk-%s.0: window, menus and tooltips clear the base sheet's gradients (background-image: none) under their ground" % v)
    d0, di, dh, da = (rule("button.destructive-action"), rule("button.destructive-action image"),
                      rule("button.destructive-action:hover"), rule("button.destructive-action:active"))
    ok("color: #FF5C7A" in d0 and "background-color: #0E0C11" in d0 and "color: #FF5C7A" in di
       and "color: #F3EEF2" in dh and "rgba(255, 92, 122, 0.8)" in dh and "color: #F3EEF2" in da and "border-color: #FF5C7A" in da
       and "color: #F3EEF2" in rule("button.destructive-action:hover image"),
       "gtk-%s.0: the destructive button is whole (rest, icon, hover, pressed) in the look's red, no orange or gold left to show through" % v)
    wc = re.search(r"headerbar windowcontrols button:not\(\.suggested-action\):not\(:checked\):not\(\.flat\),[^{]*windowcontrols button, button\.titlebutton \{([^}]*)\}", plain)
    hb = plain.find("headerbar button:not(.suggested-action):not(:checked):not(.flat), .titlebar button")
    ok(wc is not None and 0 <= hb < wc.start() and all(d in wc.group(1) for d in ("background-color: transparent", "background-image: none", "border-color: transparent", "box-shadow: none"))
       and re.search(r"windowcontrols button\.close:hover, button\.titlebutton\.close:hover \{[^}]*color: #FF5C7A", plain) is not None,
       "gtk-%s.0: the window's own controls are bare again (after, and heavier than, the header-button rule), close goes red" % v)
    if v == "4":
        ok("button:focus-visible" in plain and "switch:focus-visible" in plain and "scale:focus-visible slider" in plain
           and re.search(r"(?<![a-z])button:focus[, {]", plain) is None and "entry:focus, spinbutton:focus { outline" in plain,
           "gtk-4.0: the keyboard ring is :focus-visible on what a pointer can click; fields keep :focus")
        root = re.search(r":root \{([^}]*)\}", G4.search(body).group(0) if G4.search(body) else "")
        var = dict(re.findall(r"--([a-z-]+): ([^;]+);", root.group(1))) if root else {}
        defs = dict(re.findall(r"@define-color ([a-z_]+) ([^;]+);", body))
        need = ("window-bg-color view-bg-color headerbar-bg-color sidebar-bg-color card-bg-color popover-bg-color dialog-bg-color borders "
                "headerbar-border-color sidebar-border-color accent-color accent-bg-color accent-fg-color warning-color error-color destructive-color").split()
        ok(all(n in var for n in need) and all(defs.get(n.replace("-", "_")) == val for n, val in var.items()) and len(var) >= len(need),
           "gtk-4.0: a :root block carries every named colour as a CSS variable, each equal to its @define-color (%d variables)" % len(var))
        ok(css.rfind(":root {") > css.index(B), "gtk-4.0: that :root block is the last one in the sheet (the base sheet's ICE variables are above it)")
    else:
        ok(":focus-visible" not in plain and ":root" not in plain, "gtk-3.0: no :focus-visible and no :root variables (GTK 3 implements neither)")
ok(len(shared) == 2 and shared["3"] == shared["4"], "the GTK 3 and GTK 4 glass layers are the same rules (but for GTK 4's :root variables and :focus-visible)")

# ---------------------------------------------------------------- 3. no cold or rose hue left in the sheets
LADDER = [BLACK, ONYX, T2, T1, W]
def lin(c): c /= 255.0; return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4
def lum(c): return 0.2126 * lin(c[0]) + 0.7152 * lin(c[1]) + 0.0722 * lin(c[2])
def at(t):
    n = len(LADDER) - 1; x = max(0.0, min(1.0, t)) * n; i = min(n - 1, int(x)); f = x - i
    return tuple(LADDER[i][k] + (LADDER[i + 1][k] - LADDER[i][k]) * f for k in range(3))
def on_ladder(y):
    lo, hi = 0.0, 1.0
    for _ in range(40):
        mid = (lo + hi) / 2
        if lum(at(mid)) < y: lo = mid
        else: hi = mid
    return tuple(int(round(v)) for v in at((lo + hi) / 2))
def off_look(c):
    """a cold or rose hue that is not already on the ladder (reds, ambers and greens keep their meaning)"""
    mx, mn = max(c), min(c); ch = mx - mn
    if ch == 0: return False
    h, l, s = colorsys.rgb_to_hls(c[0] / 255.0, c[1] / 255.0, c[2] / 255.0)
    if not (165 <= h * 360 <= 345): return False
    if not (ch >= 2 if mx <= 40 else (ch >= 10 and s >= 0.08)): return False
    o = on_ladder(lum(c))
    return max(abs(o[k] - c[k]) for k in range(3)) > 2
def own_rules(css):
    """the sheet's own rules: comments, the two generated blocks and the glass layer taken out"""
    for a, b in (("/* nyxus-accent-begin */", "/* nyxus-accent-end */"), ("NYXUS-THEME-GENERATED-BEGIN", "NYXUS-THEME-GENERATED-END"), (B, E)):
        if a in css and b in css: css = css[:css.index(a)] + css[css.index(b) + len(b):]
    return re.sub(r"/\*.*?\*/", "", css, flags=re.S)
for v, css in sheets.items():
    cs = colours(own_rules(css)); left = sorted({hx(c) for c in cs if off_look(c)})
    ok(len(cs) > 300 and not left, "gtk-%s.0/gtk.css: %d colours in its own rules, none cold or rose (left: %s)" % (v, len(cs), left[:8]))
    ok(all(hx(c) not in ("#071318", "#100B26", "#7FE8FF", "#040B0E") for c in cs) and (79, 127, 166) not in cs,
       "gtk-%s.0/gtk.css: the named conflicts (#071318, #100b26, #7fe8ff, #040b0e, steel blue 79,127,166) are gone from its rules" % v)
ok(off_look((0x07, 0x13, 0x18)) and off_look((0x7F, 0xE8, 0xFF)) and off_look((0xAE, 0x20, 0x6C)) and off_look((0x10, 0x0B, 0x26))
   and not off_look((0xFF, 0x5C, 0x7A)) and not off_look((0x2C, 0xF5, 0x97)) and not off_look((0x9B, 0x62, 0x1B)) and not off_look(T2),
   "self-check: the hue test still catches teal, cyan, rose and violet-navy, and still passes red, green, gold and the plum label")

# ---------------------------------------------------------------- 4. the Python palette's structural constants
pal = (repo / "opt/nyxus/nyxus_palette.py").read_text(encoding="utf-8")
STRUCT = """WHITE_OFF GREY_LIGHT GREY_MID GREY_TERTIARY INK_FADED VOID SURFACE ELEVATED CHROME_DEEP CHROME_DARK CHROME_SHADE
CHROME_BODY CHROME_EDGE CHROME_BORDER RIM_LIGHT RIM_DIM SEAM_STRUCTURAL SEAM_IDLE BLACK_SMOKE BLACK_INK BLACK_VOID
SWELL_GROUND_TOP SWELL_GROUND_MID SWELL_GROUND_FOOT PANEL_MID SHELF_DEEP GLACIER CARD_SEAM CARD_RULE CARD_GLOW CARD_SHADOW
GLASS_CROWN GLASS_LIP GLASS_LIP_OUT GLASS_SHEEN GLASS_SHEEN_OUT GLAZE_TOP GLAZE_MID GLAZE_FOOT BLEED_A BLEED_A_OUT BLEED_B
BLEED_B_OUT BLEED_C BLEED_C_OUT HUD_VOID HUD_CARD_BG HUD_CARD_HOVER""".split()
def const(name):
    m = re.search(r"^%s\s*=\s*(\([^)]*\)|\"[^\"]*\")" % name, pal, re.M | re.S)
    if not m: raise SystemExit("FAIL nyxus_palette.py has no constant " + name)
    return re.sub(r"(?m)(?<=[\",\s])#(?![0-9a-fA-F]{6}\").*$", "", m.group(1))      # a trailing comment inside a tuple
# P1-T7 (12-18): two of the glass's three pools are the shell glass's own plum (the corner pools), by name and by value;
# every other structural constant is held to the ladder as before
VELVET = {n: POOL for n in ("BLEED_A", "BLEED_A_OUT", "BLEED_C", "BLEED_C_OUT")}
ok(all(colours(const(n)) == [c] for n, c in VELVET.items()), "nyxus_palette.py: pools 1 and 3 are the corner plum (#55144B), each fading to nothing in its own colour")
hued = {n: [hx(c) for c in colours(const(n)) if off_look(c) and VELVET.get(n) != c] for n in STRUCT}
hued = {n: v for n, v in hued.items() if v}
ok(not hued, "nyxus_palette.py: %d structural constants, none cold or rose (left: %s)" % (len(STRUCT), hued))
ok('WHITE_OFF         = "%s"' % hx(T1).lower() in pal and 'VOID              = "%s"' % hx(ONYX).lower() in pal,
   "nyxus_palette.py: the words are Theme.swaT1 and the void is Onyx")
ok('"rgba(ffffffff) rgba(f3eef2ee) rgba(c2bec3cc) "' in pal and '"rgba(05040799) rgba(000000ff) 135deg"' in pal
   and '"rgba(f3eef222) rgba(c2bec311) rgba(00000044) 135deg"' in pal and "edf1ff" not in const("RIM_GRADIENT_135") + const("RIM_GRADIENT_INACTIVE_135"),
   "nyxus_palette.py: the window rim gradients are the words, the plum label and Onyx (no ICE hex left in them)")
ok(all(s in pal for s in ('TEAL              = "#0aa2d6"', 'MARK              = "#ae206c"', 'STATE_FOCUS       = "#0aa2d6"',
                          '"teal":   ("#026282", "#0aa2d6", "#5cc6ea")', '"#7d3dff",   # prism violet', '"#0aa2d6",   # 6  cyan')),
   "nyxus_palette.py: the accent sweep, the state ladder, the accent families, the terminal set and FORBIDDEN are as they were")

print("test_p1t1_glass_palette: %s" % ("PASS" if not bad else "FAIL (%d)" % bad))
sys.exit(1 if bad else 0)
