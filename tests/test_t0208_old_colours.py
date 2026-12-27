#!/usr/bin/env python3
"""T-0208: no old colour comes up outside quickshell/.

The owner, 2026-12-24, about the finished 2.0 image: "those shouldnt be that color thats old" and "nothing old should
come up". The look is black glass, pure white and a LITTLE dark wine. The terminal (ghostty/) is not looked at. This reads the files the image ships and fails on
a colour of the summer: ice blue, teal, cyan, indigo, violet, orchid, plum, copper, gold.

  the colours   every colour a listed file writes, in whatever way that file writes one, judged by its hue. Black, grey
                and white pass, the wine passes, and red, amber and green pass where they mean something (SIGNS).
  the rest      what a colour scan cannot see: the Qt boxes differ, the ids of the packed browser files belong to them,
                the sky has no glow, the cursor has no old colour in either of its formats, the names in the settings exist.
  the proof     an old colour is put back into each kind of file, in memory, and has to be found.

T0208_REPO=DIR looks at another checkout (the base must be red).
"""
import colorsys, hashlib, io, json, os, re, struct, sys, zipfile
from pathlib import Path

REPO = Path(os.environ.get("T0208_REPO") or Path(__file__).resolve().parent.parent).resolve()
bad = []


def ok(cond, what, more=""):
    print(("  ok    " if cond else "  FAIL  ") + what + ("" if cond or not more else ": %s" % (more,)))
    if not cond:
        bad.append(what)


def read(rel):
    return (REPO / rel).read_text(encoding="utf-8")


# ── what counts as old ────────────────────────────────────────────────────────────────────────────────────────
# The plum and orchid of the summer have the wine's hue, so they are named; every other old colour is found by its hue.
NAMED = {"ae206c", "891955", "630e3c", "a61462", "521e72", "d765a2", "ff1493", "ffb3d9", "ffa6d0", "ff4f9e", "eda0f6"}


def kind(rgb):
    """'' for black, grey, white and the wine; otherwise the family of the colour."""
    r, g, b = rgb
    if "%02x%02x%02x" % rgb in NAMED:
        return "plum"
    top, spread = max(rgb), max(rgb) - min(rgb)
    if spread <= 10 or spread / top <= 0.20 and spread <= 36:       # a tint nobody sees as a colour
        return ""
    h = colorsys.rgb_to_hsv(r / 255, g / 255, b / 255)[0] * 360
    if 312 <= h <= 337:
        return ""                                                   # the wine, from poolGlass to its lightest step
    for name, lo, hi in (("red", 337, 360), ("red", 0, 12), ("copper", 12, 28), ("amber", 28, 50), ("yellow", 50, 75),
                         ("green", 75, 160), ("cyan", 160, 200), ("blue", 200, 245), ("violet", 245, 312)):
        if lo <= h <= hi:
            return name
    return "?"


HEX, RGBA = r"#([0-9a-fA-F]{6})(?![0-9a-fA-F])", r"rgba?\(\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)"


def tup(h):
    return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))


def css(t):
    t = re.sub(r"/\*.*?\*/", "", t, flags=re.S)
    return [tup(h) for h in re.findall(HEX, t)] + [tuple(map(int, m)) for m in re.findall(RGBA, t)]


def lines(t, mark="#"):
    """An ini-like file: a line that starts with the comment mark is a comment."""
    return "\n".join(l for l in t.splitlines() if not l.lstrip().startswith(tuple(mark)))


def conf(t):
    return css(lines(t))


def cava(t):
    return css(lines(t, "#;"))


def qtconf(t):
    return [tup(h) for h in re.findall(r"#[0-9a-fA-F]{2}([0-9a-fA-F]{6})\b", lines(t))]


def hypr(t):
    return [tup(h) for h in re.findall(r"rgba?\(([0-9a-fA-F]{6})(?:[0-9a-fA-F]{2})?\)", lines(t))]


def hyprlock(t):
    """hyprlock writes rgba(1, 2, 3, 0.5), rgb(020506) and ##a1b2c3 inside a text; the accent file also one number a line."""
    one = re.findall(r"^\$nyxus_accent_[rgb] = (\d+)$", t, re.M)
    return css(lines(t)) + hypr(t) + ([tuple(map(int, one))] if len(one) == 3 else [])


def qml(t):
    """QML: #rrggbb or #aarrggbb in quotes; // starts a comment."""
    t = re.sub(r"(?m)(^|\s)//.*$", "", re.sub(r"/\*.*?\*/", "", t, flags=re.S))
    return [tup(h) for h in re.findall(r"[\"'](?:#[0-9a-fA-F]{2}|#)([0-9a-fA-F]{6})[\"']", t)]


# Theme.qml's plum glass, the ground of every GTK window since 12-11, and the pools in its corners (P1-T7)
PLUM_GLASS = {(0x11, 0x04, 0x0F), (85, 20, 75)}


def gtk(t):
    """What the rules of a GTK sheet paint. A named colour (@define-color, --name) paints nothing until a rule asks for it."""
    t = re.sub(r"@define-color[^;]*;|--[\w-]+\s*:[^;]*;", "", re.sub(r"/\*.*?\*/", "", t, flags=re.S))
    return [c for c in css(t) if c not in PLUM_GLASS]


def svg(t):
    return css(re.sub(r"<!--.*?-->", "", t, flags=re.S))


def syslinux(t):
    return [tup(h) for h in re.findall(r"#[0-9a-fA-F]{2}([0-9a-fA-F]{6})\b", t)]


def crx(raw):
    """Every colour in a packed extension: the theme's own list and the page's style sheets."""
    z, out = zipfile.ZipFile(io.BytesIO(raw[raw.index(b"PK\x03\x04"):])), []
    for n in z.namelist():
        t = z.read(n).decode()
        out += theme(t) if n == "manifest.json" else css(t) if n.endswith((".css", ".html", ".js")) else []
    return out


def theme(t):
    return [tuple(v) for v in json.loads(t).get("theme", {}).get("colors", {}).values()]


def desktop(t):
    return css(lines("\n".join(l for l in t.splitlines() if re.match(r"\s*([A-Z_]+ = \"#|.*rgba?\()", l))))


# what a file may say in a colour that has a meaning
SIGNS = {"red", "amber", "green"}
FILES = [
    ("btop/themes/nyxus-galaxy.theme", conf, {"red", "amber"}), ("btop/themes/nyxus-prism.theme", conf, {"red", "amber"}),
    ("hypr/scripts/nyxus-galaxy-pulse.sh", hypr, set()), ("cava/config", cava, set()),
    ("bin/nyxus-shell-fallback", css, {"red"}),
    ("bin/nyxus-context-menu.sh", conf, set()),
    ("dunst/dunstrc", conf, {"red"}), ("dunst/nyxus-accent.conf", conf, set()),
    ("chromium/theme/manifest.json", theme, set()),
    ("chromium/theme/nyxus-theme.crx", crx, set()), ("chromium/newtab/nyxus-newtab.crx", crx, set()),
    ("hypr/hyprland.conf", hypr, set()), ("hypr/conf.d/nyxus-cometfire.conf", hypr, set()),
    ("hypr/conf.d/nyxus-hyprland-general.conf", hypr, set()), ("hypr/conf.d/nyxus-hyprland-flair.conf", hypr, {"amber"}),
    ("opt/nyxus/desktop/nyxus_desktop.py", desktop, set()),
    ("iso-builder/profile/syslinux/archiso_head.cfg", syslinux, set()),
]
FILES += [("qt%sct/%s" % (v, f), r, set()) for v in "56" for f, r in (("colors/nyxus-rose.conf", qtconf), ("colors/nyxus-galaxy.conf", qtconf), ("qss/nyxus-galaxy.qss", css))]
# T-0213: the menus and the spare lock screen that show when the shell can not, or when a person starts them by hand
FILES += [("rofi/%s.rasi" % n, css, set()) for n in ("nyxus", "launcher", "startmenu", "nyxus-accent")] + [
    ("rofi/power.rasi", css, {"red"}), ("wlogout/style.css", css, {"red"}), ("swaync/style.css", css, {"red"}),
    ("hypr/hyprlock.conf", hyprlock, {"red", "amber"}), ("hypr/hyprlock-accent.conf", hyprlock, set())]
FILES += [("gtk-%s.0/nyxus-accent.css" % v, css, set()) for v in "34"]
# T-0214: the installer's two keyboard pages, and the big GTK sheets
FILES += [("iso-builder/profile/airootfs/etc/calamares/nyxus/InstallKeys.qml", qml, {"red"})] + [("gtk-%s.0/gtk.css" % v, gtk, SIGNS) for v in "34"]
SIGN_ICONS = {"dialog-error": {"red"}, "window-close-symbolic": {"red"}, "dialog-warning": {"amber"}, "not-allowed": {"red"}}


def load(rel):
    p = REPO / rel
    return p.read_bytes() if p.suffix == ".crx" else p.read_text(encoding="utf-8")


def old(colours, may):
    """The colours that are neither the look nor an allowed meaning."""
    return sorted({"#%02x%02x%02x %s" % (c + (kind(c),)) for c in colours if kind(c) and kind(c) not in may})


print("1. the files")
for rel, reader, may in FILES:
    got = reader(load(rel))
    ok(got and not old(got, may), "%s: %d colours, none of them old" % (rel, len(got)), old(got, may) or "no colour was read")
icons = sorted((REPO / "icons").glob("NYXUS-Dark/**/*.svg")) + sorted((REPO / "icons/NYXUS-Aurora/hyprcursors").glob("**/*.svg"))
wrong = {str(p.relative_to(REPO)): o for p in icons for o in [old(svg(p.read_text(encoding="utf-8")), SIGN_ICONS.get(p.stem, set()))] if o}
ok(len(icons) > 200 and not wrong, "%d icons and cursors, none in an old colour" % len(icons), list(wrong.items())[:5])
ok(not [p for p in icons if "<image" in p.read_text(encoding="utf-8")], "no icon hides a picture, which this could not look into")

THEME = json.loads(read("chromium/theme/manifest.json"))["theme"]["colors"]
# the owner's own browser colours, from their laptop (2026-12-24)
OWNERS = {"frame": "000000", "background_tab": "000000", "ntp_background": "000000", "toolbar": "0a090c",
          "omnibox_background": "121015", "omnibox_text": "f3eef2", "tab_text": "f3eef2", "toolbar_button_icon": "e9e4e8",
          "tab_background_text": "b0aab0", "tab_background_text_incognito": "b0aab0"}
ok(all("%02x%02x%02x" % tuple(THEME.get(k, ())) == v for k, v in OWNERS.items() if len(THEME.get(k, ())) == 3)
   and set(OWNERS) <= set(THEME), "the browser theme has the owner's black colours")
ok(not css(read("chromium/newtab/newtab.css") + read("chromium/newtab/newtab.html") + read("chromium/newtab/newtab.js")), "the new-tab page writes no colour of its own, only the browser theme's")

def lum(c):
    f = lambda v: v / 12.92 if v <= 0.04045 else ((v + 0.055) / 1.055) ** 2.4
    return sum(k * f(v / 255) for k, v in zip((0.2126, 0.7152, 0.0722), c))


def contrast(a, b):
    a, b = sorted((lum(a), lum(b)), reverse=True)
    return (a + 0.05) / (b + 0.05)


print("2. the Qt programs")
for f in ("colors/nyxus-rose.conf", "colors/nyxus-galaxy.conf", "qss/nyxus-galaxy.qss"):
    ok(load("qt5ct/" + f) == load("qt6ct/" + f), "Qt 5 and Qt 6 read the same " + f)
for f in ("nyxus-rose.conf", "nyxus-galaxy.conf"):
    rows = {m[1]: [tup(c.strip()[3:]) for c in m[2].split(",")] for m in re.finditer(r"^(\w+)_colors=(.*)$", load("qt6ct/colors/" + f), re.M)}
    ok(sorted(rows) == ["active", "disabled", "inactive"] and all(len(r) == 21 for r in rows.values()), f + ": three rows of 21 colours")
    pairs = ((0, 10), (6, 9), (8, 1), (13, 12), (14, 10), (15, 10), (19, 18), (20, 9))
    ok(all(contrast(rows[r][a], rows[r][b]) >= 4.5 for r in ("active", "inactive") for a, b in pairs), f + ": every text can be read on its ground")
qss = re.sub(r"/\*.*?\*/", "", load("qt6ct/qss/nyxus-galaxy.qss"), flags=re.S)


def rule(sel):
    """What the sheet says in all rules that name exactly this selector, a later one winning."""
    d = {}
    for m in re.finditer(r"([^{}]+)\{([^}]*)\}", qss):
        if sel in [s.strip() for s in m[1].split(",")]:
            d.update((k.strip(), v.strip()) for k, v in (x.split(":", 1) for x in m[2].split(";") if ":" in x))
    return d


box, tick, focus = rule("QCheckBox::indicator"), rule("QCheckBox::indicator:checked"), rule("QCheckBox::indicator:focus")
ok(tick.get("background-color") not in (None, box.get("background-color")) and "url(" in tick.get("image", ""), "a ticked box is filled and has a tick")
ok(focus.get("border-color") and focus["border-color"] not in (tick.get("border-color"), box.get("border", "").split()[-1]), "a focused box has an edge of its own, ticked or not")
ok(qss.rindex(":focus") > max(qss.rindex("indicator:checked"), qss.rindex("QPushButton:default"), qss.rindex("indicator:hover")), "the focus edge comes last, so nothing paints over it")
m = re.search(r"url\(/usr/share/(icons/[^)]+)\)", tick.get("image", ""))
ok(m and (REPO / m[1]).is_file(), "the tick is a picture the icon package ships")
bar, chunk = rule("QProgressBar"), rule("QProgressBar::chunk")
ok(all(contrast(tup(bar["color"][1:]), tup(x["background-color"][1:])) >= 4.5 for x in (bar, chunk)), "the text over a progress bar reads on the bar and on the track")
kde = read("bin/nyxus-kde-look")
now = re.search(r'else \("([\d,]+)", "([\d,]+)", "([\d,]+)"\)', kde)
ok(now and [kind(tuple(map(int, g.split(",")))) for g in now.groups()] == ["green", "red", "amber"], "KDE programs: ok is green, an error red, a warning amber")

print("3. the browser")
for d, idf, pack in (("theme", "theme.id", "nyxus-theme.crx"), ("newtab", "newtab.id", "nyxus-newtab.crx")):
    raw, want = load("chromium/%s/%s" % (d, pack)), read("chromium/%s/%s" % (d, idf)).strip()
    head = raw[12:12 + struct.unpack("<I", raw[8:12])[0]]
    # a packed file carries the signer's public key (a DER SubjectPublicKeyInfo); the id is the start of its hash
    keys = [head[i:i + 4 + struct.unpack(">H", head[i + 2:i + 4])[0]] for i in range(len(head) - 4) if head[i:i + 2] == b"\x30\x82" and head[i + 4:i + 6] == b"\x30\x0d"]
    ids = ["".join(chr(97 + int(c, 16)) for c in hashlib.sha256(k).hexdigest()[:32]) for k in keys]
    ok(want in ids, "%s names the id %s has" % (idf, pack), (want, ids))
    z = zipfile.ZipFile(io.BytesIO(raw[raw.index(b"PK\x03\x04"):]))
    same = all(z.read(n) == (REPO / "chromium" / d / n).read_bytes() for n in z.namelist() if n != "tokens.css" and n != "manifest.json")
    ok(same and json.loads(z.read("manifest.json")) == json.loads(read("chromium/%s/manifest.json" % d)), pack + " was packed from the files beside it")
    gone = re.search(r"RETIRED = \{.*\}", read("quickshell/browser-io.py"))
    ok(gone and want not in gone[0], "the id of today is not on the list of old ones")

print("4. the sky, the start and the names")
for v in "34":
    t = re.sub(r"/\*.*?\*/", "", read("gtk-%s.0/gtk.css" % v), flags=re.S)
    glow = [m[1].strip() for m in re.finditer(r"([^{}]+)\{([^}]*)\}", t) if "radial-gradient" in m[2] and re.match(r"window\.background\b[^ ,]*$", m[1].strip())]
    ok(glow and all(":not(.nyx-transparent)" in s for s in glow), "gtk-%s.0: a window that is see-through on purpose gets no glow, so the sky stays black" % v, glow)
start = read("bin/nyxus-wallpaper-autostart")
default = re.search(r'^DEFAULT="/usr/share/backgrounds/nyxus/([^"]+)"', start, re.M)[1]
shown = [l.split("|")[0].split()[0] for l in read("quickshell/wallpaper-set.list").splitlines() if l.strip() and not l.startswith("#")]
ok(any(Path(default).stem in s or s in default for s in shown) and "alien" not in default, "the first wallpaper is one Settings offers", default)
ok((REPO / "hypr/walls" / default).is_file(), "and it is in the image")
still = re.search(r'^SKY_STILL="([^"]+)"', start, re.M)[1]
ok(still == "/usr/share/nyxus-greeter/stars-earth-still.png" and (REPO / "quickshell/greeter/stars-earth-still.png").is_file(), "the still of the first frame is in the image", still)
ok(default in read("opt/nyxus/desktop/nyxus_desktop.py") and "starlight-galaxy" not in read("opt/nyxus/desktop/nyxus_desktop.py"), "the desktop's own fallback is the same picture")
hl = lines(read("hypr/hyprland.conf"))
ok("galaxy-pulse" not in hl and "nyxus-dream" not in hl, "no key starts the comet pulse or the dream protocol")
edge = re.search(r"^\s*col\.active_border\s*=\s*(.+?) (\d+deg)", hl, re.M)
pulse = read("hypr/scripts/nyxus-galaxy-pulse.sh")
ok('COLORS="%s"' % edge[1] in pulse and '"$COLORS %s"' % edge[2] in pulse, "run by hand, the comet pulse spins the window's own edge and leaves it as it was", edge.groups())
ok(lines(read("btop/themes/nyxus-prism.theme")).split() == lines(read("btop/themes/nyxus-galaxy.theme")).split(), "btop's two house themes have the same colours")
names = set(re.findall(r"(?:CURSOR_THEME,|setcursor )(\S+)", hl))
ok(names and all((REPO / "icons" / n / "index.theme").is_file() for n in names), "the cursor theme the desktop asks for is in the image", names)
ok(re.search(r"^MENU COLOR title +\S+ #e0ffffff ", read("iso-builder/profile/syslinux/archiso_head.cfg"), re.M), "the boot menu's title is white")
ok(re.search(r'^ANSI_COLOR="38;5;(231|255|15)"$', read("iso-builder/profile/airootfs/etc/os-release"), re.M), "the system's name is white in a boot log")


def cursor_pixels(raw):
    n = struct.unpack("<I", raw[12:16])[0]
    for i in range(n):
        t, _, p = struct.unpack("<3I", raw[16 + 12 * i:28 + 12 * i])
        if t == 0xFFFD0002:
            w, h = struct.unpack("<2I", raw[p + 16:p + 24])
            px = raw[p + 36:p + 36 + 4 * w * h]
            for j in range(0, len(px), 4):
                b, g, r, a = px[j:j + 4]
                if a > 100:
                    yield tuple(min(255, c * 255 // a) for c in (r, g, b))


for p in sorted((REPO / "icons/NYXUS-Aurora/cursors").iterdir()):
    if not p.is_symlink():
        o = old(set(cursor_pixels(p.read_bytes())), {"red", "copper"} if p.name == "not-allowed" else set())
        ok(not o, "cursor %s has no old colour" % p.name, o[:4])

print("5. the menus and the spare lock screen")
ok(not re.search(r"@import|nyxus-palette", re.sub(r"/\*.*?\*/", "", read("wlogout/style.css") + "".join(p.read_text(encoding="utf-8") for p in (REPO / "rofi").glob("*.rasi")), flags=re.S)),
   "nothing here reads the palette copies beside it, which still list the old colours")
m = re.search(r'^\s*icon-theme:\s*"([^"]+)"', read("rofi/config.rasi"), re.M)
ok(m and (REPO / "icons" / m[1] / "index.theme").is_file(), "the rofi menus use the white icons of the image", m and m[1])
lock = lines(read("hypr/hyprlock.conf"))
known = set(re.findall(r"^(\$\w+)", read("hypr/hyprlock-accent.conf"), re.M))
asked = set(re.findall(r"\$nyxus_\w+", lock))
ok(asked <= known, "the lock screen asks for no colour that has no value", asked - known)
keys = r"(?:color|shadow_color|outer_color|inner_color|font_color|check_color|fail_color|capslock_color)"
rows = re.findall(r"^\s*(%s)\s*= (.*)$" % keys, lock, re.M)
one = r"rgba\(\d+, \d+, \d+, [\d.]+\)"
ok(len(rows) > 40 and all(re.fullmatch(r"rgb\([0-9a-f]{6}\)|%s(?: %s \d+deg)?" % (one, one), v) for _, v in rows), "every colour of the lock screen is written so that hyprlock can read it",
   [v for _, v in rows if not re.fullmatch(r"rgb\([0-9a-f]{6}\)|%s(?: %s \d+deg)?" % (one, one), v)])

print("6. the installer's keyboard pages and the buttons that delete")
page, sheet = read("iso-builder/profile/airootfs/etc/calamares/nyxus/InstallKeys.qml"), read("installer/calamares/branding/nyxus/stylesheet.qss")
ground = re.search(r'^    color: "#([0-9a-f]{6})"', page, re.M)[1]
ok(re.search(r"^ \*   ground +#%s " % ground, sheet, re.M), "the pages stand on the ground of the installer's sheet", ground)
warn = re.search(r'objectName: "mixed";.*?color: "#([0-9a-f]{6})"', page)[1]
ok(kind(tup(warn)) == "red" and contrast(tup(warn), tup(ground)) >= 4.5, "the line that saves a person from a locked door is red and can be read", warn)
for v in "34":
    t = re.sub(r"/\*.*?\*/", "", read("gtk-%s.0/gtk.css" % v), flags=re.S)
    dead = [n for n in re.findall(r"@define-color (nyx_accent_\w+)", t) if re.search(r"@%s\b" % n, re.sub(r"@define-color [^;]*;", "", t))]
    ok(not dead, "gtk-%s.0: no rule asks for the named colours of the ice look that are still in the sheet" % v, dead)
    said = {}
    for m in re.finditer(r"([^{}]+)\{([^{}]*)\}", t):
        for s in (s.strip() for s in m[1].split(";")[-1].split(",")):
            if s.startswith("button.destructive-action") or s == "button:disabled":
                said.setdefault(s, {}).update((k.strip(), x.strip()) for k, x in (d.split(":", 1) for d in m[2].split(";") if ":" in d))
    word = lambda s: tup(said.get(s, {}).get("color", "#000000")[1:])
    b = "button.destructive-action"
    ok(kind(word(b)) == "red" and word(b) == word(b + " image") and all(contrast(word(s), tup(said[g]["background-color"][1:])) >= 4.5
       for s, g in ((b, b), (b + ":hover", b + ":hover"), (b + ":active", b + ":active"), ("button:disabled", "button:disabled"), (b + ":disabled image", "button:disabled"))),
       "gtk-%s.0: a button that deletes is red, and reads in every state" % v)
    ok(word(b + ":disabled image") == word("button:disabled"), "gtk-%s.0: switched off, its sign is as grey as its words" % v)
ok(said.get("button.destructive-action:disabled", {}).get("filter") == "none", "GTK 4: switched off, it is not dimmed a second time")

print("7. the proof: an old colour that comes back is found")
for what, reader, may, t in (
        ("an ice cursor", conf, SIGNS, "cursor-color = #7fe8ff"), ("violet text", conf, SIGNS, "palette = 4=#7a63f0"),
        ("an azure selection", conf, SIGNS, "selection-background = #274b7a"), ("copper in the tab bar", css, set(), "a { color: #D96B3C; }"),
        ("a teal rule by numbers", css, set(), "a { border: 1px solid rgba(46, 146, 232, 0.45); }"), ("violet in Qt", qtconf, set(), "active_colors=#ff6a3fe0"),
        ("orchid in Qt", qtconf, set(), "active_colors=#ffeda0f6"), ("ice in the Qt sheet", css, set(), "QProgressBar::chunk { background-color: #b7e6f2; }"),
        ("copper in the browser", theme, set(), '{"theme": {"colors": {"ntp_link": [242, 149, 95]}}}'), ("indigo in btop", conf, {"red", "amber"}, 'theme[selected_bg]="#1e03ad"'),
        ("gold in cava", cava, set(), "gradient_color_6 = '#d8a464'"), ("plum in cava", cava, set(), "gradient_color_5 = '#891955'"),
        ("cyan round a notice", conf, {"red"}, 'frame_color = "#0aa2d6"'), ("ice round a window", hypr, set(), "col.active_border = rgba(7fe8ffff) 45deg"),
        ("azure trail", hypr, set(), "color = rgba(064f95aa)"), ("a blue icon", svg, set(), '<path fill="#52a0ea"/>'), ("a pink icon", svg, set(), '<path fill="#d765a2"/>'),
        ("teal in a rofi menu", css, set(), "* { active: #0aa2d6; }"), ("gold in a rofi menu", css, set(), "* { gold: #9b621b; }"),
        ("azure round a wlogout tile", css, {"red"}, "button { border-color: rgba(79, 127, 166, 0.55); }"), ("ice in swaync", css, {"red"}, "scrollbar slider { background-color: #b7e6f2; }"),
        ("an ice clock on the lock screen", hyprlock, {"red", "amber"}, "    color       = rgba(127, 232, 255, 0.34)"), ("violet in a lock screen text", hyprlock, {"red", "amber"}, "text = <span foreground='##7a63f0'>x</span>"),
        ("an ice accent, one number a line", hyprlock, set(), "$nyxus_accent_r = 183\n$nyxus_accent_g = 230\n$nyxus_accent_b = 242"),
        ("teal round the box on an installer page", qml, {"red"}, 'border.color: "#0aa2d6"'), ("an orange warning in the installer", qml, {"red"}, 'color: "#ff7847"; x: 1'),
        ("orange on a button that deletes", gtk, SIGNS, "button { color: #ff7847; }"), ("ice in a GTK rule", gtk, SIGNS, "@define-color a #111111; row { border-color: rgba(183, 230, 242, 0.2); }"),
        ("the cyan boot title", syslinux, set(), "MENU COLOR title 1;36;44 #9033ccff #a0000000 std")):
    ok(old(reader(t), may), what)
ok(not old(conf("a = #050407 #f4f1f6 #a8a4ac #7e7a84 #701848 #9d3a6f #340e28 #b3608a #989eaa"), set()), "black, white, grey and the wine are not taken for old")

print("test_t0208_old_colours: %s" % ("PASS" if not bad else "FAIL (%d)" % len(bad)))
sys.exit(1 if bad else 0)
