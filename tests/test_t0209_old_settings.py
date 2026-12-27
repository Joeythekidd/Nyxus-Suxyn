#!/usr/bin/env python3
"""T-0209: nothing of the older looks comes up in Settings, Help, Reader or High contrast.

Part 1 reads the tree. Part 2 loads the real Prefs, Theme and SettingsCatalog off-screen, once for every accent an older settings
file can hold and once for High contrast. Part 3 puts old values back into a copy, one at a time, and wants part 1 or 2 to object.
"""
import colorsys
import json
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
OLD_ACCENTS = ("ice", "orchid", "copper")
bad = 0


def ok(cond, msg, extra=""):
    global bad
    print(("PASS " if cond else "FAIL ") + msg + ("" if cond or not extra else ": %s" % (extra,)))
    bad += not cond


def rgb(h):
    h = h.lstrip("#")[-6:]
    return [int(h[i:i + 2], 16) / 255 for i in (0, 2, 4)]


def lum(h):
    c = [x / 12.92 if x <= 0.04045 else ((x + 0.055) / 1.055) ** 2.4 for x in rgb(h)]
    return 0.2126 * c[0] + 0.7152 * c[1] + 0.0722 * c[2]


def contrast(a, b):
    hi, lo = sorted((lum(a), lum(b)), reverse=True)
    return (hi + 0.05) / (lo + 0.05)


def family(h):
    """grey, wine (the look's one colour), warm, or old (green to purple, which is what the older looks were drawn in)"""
    hue, sat, val = colorsys.rgb_to_hsv(*rgb(h))
    if max(rgb(h)) - min(rgb(h)) <= 0.045 or val < 0.05: return "grey"
    deg = hue * 360
    return "wine" if 305 <= deg <= 350 else "warm" if deg < 60 or deg > 350 else "old"


def code(t):
    return re.sub(r"(?m)(^|\s)//[^\n]*", "", t)


def read_problems(root):
    """What is wrong with the files of a tree."""
    qs, out = root / "quickshell", []
    def say(cond, msg):
        if not cond: out.append(msg)
    rd = lambda p: (root / p).read_text(encoding="utf-8")
    # 1 the accent
    ap = code(rd("quickshell/SetPageAppearance.qml"))
    row = ap[ap.index('key: "accent_tone"'):]; row = row[:row.index("tone: page.tone")]
    say(re.findall(r'value: "(\w+)"', row) == ["white", "wine"], "accent: the page offers White and Wine")
    say('defaultValue: "white"' in row and re.search(r"\n\s*value: Prefs\.accentTone\n", row), "accent: the row shows the accent the shell runs on")
    say('var order = ["white", "wine"];' in ap, "accent: the chip steps through the same two")
    # 2 the browser page
    br = rd("quickshell/SetPageBrowser.qml")
    say(not re.search(r'qsTr\("[^"]*\b(void ground|ice text|copper)\b', br, re.I), "browser: the page says black, white and wine")
    # 3 Help
    hp = rd("quickshell/nyxus_help_content.py")
    say('"What\'s new in version 2.0"' in hp and "What's new in version 1.0" not in hp and "first full release" not in hp, "help: what's new is about 2.0")
    say(not re.search(r"\bplum\b|\bglacier\b|\bviolet\b|\borchid\b|\*\*Swirl colour\*\*", hp, re.I), "help: names no colour of an older look")
    say("encryption is **not** offered" not in hp and "Encrypt system" in hp, "help: the installer's encryption is told as it is")
    # 4 Reader
    pal = code(rd("quickshell/ReaderPalette.js"))
    book = {n: dict(re.findall(r'(\w+): "(#\w{6})"', b)) for n, b in re.findall(r"(\w+):\s*\{ (label: [^}]*dark: \w+) \}", pal)}
    say(sorted(book) == ["night", "nyxus", "paper", "sepia"], "reader: the four pages are read")
    for n, t in book.items():
        say("old" not in map(family, t.values()), "reader %s: no teal, blue or violet" % n)
        say(contrast(t["bg"], t["ink"]) >= 7 and contrast(t["bg"], t["link"]) >= 4.5 and contrast(t["sel"], t["selInk"]) >= 7, "reader %s: text, links and chosen words are readable" % n)
    marks = [re.search(r'var %s = "(#\w{6})"' % k, pal).group(1) for k in ("findAll", "findNow", "coverInk", "coverDim", "coverRule")]
    say(family(marks[0]) == "wine" and marks[1].upper() == "#FFBB12", "reader: matches are wine, the one you are at is amber")
    covers = re.findall(r'\["(#\w{6})", "(#\w{6})"\]', pal)
    say(len(covers) == 8 and len(set(covers)) == 8, "reader: eight covers, no two alike")
    say(all(family(c) in ("grey", "wine") for p in covers for c in p) and family(marks[4]) == "grey", "reader: covers are black, grey and wine")
    say(all(contrast(p[0], marks[2]) >= 7 and contrast(p[0], marks[3]) >= 4.5 for p in covers), "reader: the title on a cover is readable")
    # 6 the layer lab
    lab = code(rd("quickshell/SetPageLayerLab.qml"))
    cards = re.findall(r"LayerLabCard \{\s*visible: (!?)page\.lookOwnsPaint\s*tone: page\.tone\s*layerId: \"(\w+)\"", lab)
    say(sorted(cards) == sorted([("", "own")] + [("!", i) for i in ("glacier", "rose", "magma", "violet", "wine")]), "layer lab: the older dyes show only on an older look")
    # 7 the words, and the PDF guide
    qml = "\n".join(code(p.read_text(encoding="utf-8")) for p in qs.glob("SetPage*.qml"))
    under = [s for s in re.findall(r'qsTr\("([^"]*)"\)', qml) if re.search(r"plum glass|a little plum", s, re.I) and not s.startswith("One look for the whole system: glacier")]
    say(not under, "words: no page speaks of plum glass %s" % under)
    guide = code(rd("quickshell/firstrun-guide.py"))
    say(not [h for h in re.findall(r'HexColor\("(#\w{6})"\)', guide) if family(h) == "old"] and "#701848" in guide, "guide: its corner and headings are the look's wine")
    # 8 the update page
    up = " ".join(rd("docs/UPGRADING.md").split())
    say("asks for your password three times" in up and "Proceed with installation?" in up and "helper refused" in up, "upgrading: step 2 says what the update asks")
    say(up.count("<!-- release:channel -->") == 1 and up.count("<!-- /release:channel -->") == 1, "upgrading: the channel block stands")
    # sticky notes: every saved colour still has a paper, and the offered ones are the look's
    wd = code(rd("quickshell/Widgets.qml"))
    fn = wd[wd.index("function paperColor"):]; fn = fn[:fn.index("return \"transparent\"")]
    say(re.findall(r"return Theme\.(\w+);", fn) == ["mbW", "hcLine", "wineGraph"], "notes: white, grey and wine papers")
    # the Classic Start menu: ice-blue tiles, magenta squares and tan paint, cut off at the right
    say(not re.search(r'launcher_style"\s*$|"classic"', code(rd("quickshell/SetPageDock.qml")), re.M), "start: the Taskbar page offers no Classic menu")
    say("lv.num(\"term_opacity\", 88)" in rd("quickshell/SetLive.qml"), "overview: a new terminal is told as 88% glass")
    return out


ENTRY = """
import Quickshell
import QtQuick
ShellRoot { id: sr
  Item { id: pools; width: 900; height: 200
    MbPool { objectName: "tile"; width: 200; height: 80 }
    MbPool { objectName: "narrow"; width: 80; height: 80 }
    MbPool { objectName: "soft"; width: 200; height: 40; kind: "soft" }
    MbPool { objectName: "chip"; width: 40; height: 40; kind: "chip" }
    MbPool { objectName: "hovered"; width: 200; height: 40; kind: "none"; hover: true }
    MbPool { objectName: "gone"; width: 200; height: 80; strength: 0 }
  }
  function rims(it) {          // every outline drawn in it: [px, colour, how far outside]
    var out = [], c = it.children;
    for (var i = 0; i < c.length; i++) {
      if (!c[i].visible) continue;
      if (c[i].border !== undefined && c[i].border.width > 0) out.push([c[i].border.width, String(c[i].border.color), -c[i].x]);
      out = out.concat(sr.rims(c[i]));
    }
    return out;
  }
  Timer { interval: 250; repeat: true; running: true; property int n: 0
  onTriggered: { if (!Prefs._settingsRead && ++n < 60) return; stop();
    var o = { accent: Prefs.accentTone, hc: Theme.highContrast, start: Prefs.launcherStyle, bleed: Theme.mxBleed, ink: String(Theme.lmInk) }, ks = %s;
    for (var i = 0; i < ks.length; i++) o[ks[i]] = String(Theme[ks[i]]);
    o.rims = {}; for (var r = 0; r < pools.children.length; r++) o.rims[pools.children[r].objectName] = sr.rims(pools.children[r]);
    o.hits = {}; var qs = ["orchid", "copper", "cyan", "rose", "violet", "glacier", "gold", "theme master", "worn spots"];
    for (var q = 0; q < qs.length; q++) o.hits[qs[q]] = SettingsCatalog.search(qs[q]).filter(function (p) { return p.hit && p.key === "appearance"; }).map(function (p) { return String(p.hit.label); });
    console.log("T0209 " + JSON.stringify(o)); Qt.quit(); } } }
"""
WORDS = ("mbT1", "mbT2", "mbT3", "swaT1", "swaT2")
MARKS = ("lmLive", "wineLine", "wineGraph", "meterWine", "meterCopper", "poolGlass", "mbTrk", "mbCore", "mbLift", "swaHair", "hcEdge", "hcLine", "lookSeam", "lockSeam")


def load(root, settings):
    with tempfile.TemporaryDirectory(prefix="t0209-") as d:
        d = Path(d); tree = d / "tree"
        shutil.copytree(root / "quickshell", tree, ignore=shutil.ignore_patterns("__pycache__", "tests"))
        (tree / "zz_t0209.qml").write_text(ENTRY % json.dumps(WORDS + MARKS), encoding="utf-8")
        (d / "h/.config/nyxus").mkdir(parents=True); (d / "r").mkdir(mode=0o700)
        (d / "h/.config/nyxus/settings.json").write_text(json.dumps(dict(settings, schema_version=5)))
        env = {"PATH": "/usr/bin", "HOME": str(d / "h"), "XDG_RUNTIME_DIR": str(d / "r"), "LANG": "C.UTF-8", "QT_QPA_PLATFORM": "offscreen",
               "QML_DISABLE_DISK_CACHE": "1", "NYXUS_LOOK_OFF": "1", "PYTHONDONTWRITEBYTECODE": "1",
               "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent/bus", "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/bus"}
        r = subprocess.run(["timeout", "-k", "5", "60", "qs", "-p", str(tree / "zz_t0209.qml")], env=env, capture_output=True, text=True)
        m = re.search(r"T0209 (\{.*\})", re.sub(r"\x1b\[[0-9;]*m", "", r.stdout + r.stderr))
        return json.loads(m.group(1)) if m else {"error": (r.stdout + r.stderr)[-900:]}


def accent_problems(root, saved):
    o = load(root, {"accent_tone": saved, "launcher_style": "classic"} if saved else {})
    if "error" in o: return ["Prefs did not load: " + o["error"]]
    want = "wine" if saved == "wine" else "white"
    out = [] if o["accent"] == want else ["a saved %s reads as %s" % (saved, o["accent"])]
    if o["lmLive"].lower()[-6:] != (o["wineGraph"].lower()[-6:] if want == "wine" else "ffffff"): out.append("a saved %s paints %s" % (saved, o["lmLive"]))
    if o["start"] != "daily": out.append("a saved classic Start menu comes up")
    if family(o["swaT1"]) != "grey": out.append("words take the accent")
    hits = {q: h for q, h in o["hits"].items() if h and q != "worn spots"}
    if hits: out.append("search offers an older look: %s" % hits)
    if any(o["rims"].values()): out.append("a tile is outlined outside High contrast: %s" % o["rims"])
    if o["hits"]["worn spots"] != ["Worn spots"]: out.append("search does not find a row that is there")
    return out


def contrast_problems(root):
    o = load(root, {"high_contrast": True, "accent_tone": "copper"})
    if "error" in o: return ["Prefs did not load: " + o["error"]]
    out = [] if o["hc"] and o["bleed"] else ["high contrast leaves the one look"]
    out += ["%s is %s" % (k, o[k]) for k in WORDS + MARKS if family(o[k]) != "grey"]
    want = {"tile": [[1, o["hcLine"], 0]], "narrow": [[1, o["hcLine"], 3]], "soft": [[1, o["hcEdge"], 0]], "chip": [], "hovered": [[2, o["mbT1"], 0]], "gone": []}
    out += ["the outline of a pool (%s) is %s, not %s" % (k, o["rims"].get(k), v) for k, v in want.items() if o["rims"].get(k) != v]
    out += ["%s is too weak on black (%.1f)" % (k, contrast(o[k], "#000000")) for k in WORDS if contrast(o[k], "#000000") < 12]
    out += ["%s, an outline, is too weak on black (%.1f)" % (k, contrast(o[k], "#000000")) for k in ("hcEdge", "hcLine", "lookSeam") if contrast(o[k], "#000000") < 4.5]
    return out


PLANTS = (      # file, what stands there, the old value, which check has to object
    ("SetPageAppearance.qml", '{ value: "wine", label: qsTr("WINE") }]', '{ value: "orchid", label: qsTr("ORCHID") }]', "read"),
    ("SetPageBrowser.qml", "Black, with white letters and icons and a little dark wine", "Void ground, copper icons and accents", "read"),
    ("nyxus_help_content.py", "What's new in version 2.0", "What's new in version 1.0", "read"),
    ("ReaderPalette.js", 'var findAll = "#B04A80";', 'var findAll = "#20BBED";', "read"),
    ("ReaderPalette.js", '["#34343A", "#17171A"]', '["#12324A", "#0A1A28"]', "read"),
    ("SetPageAppearance.qml", "Black smoke with a little dark wine", "White filaments with a little plum", "read"),
    ("firstrun-guide.py", 'HexColor("#161416"), HexColor("#701848")', 'HexColor("#161416"), HexColor("#5A1F9A")', "read"),
    ("Prefs.qml", 'accentTone: adapter.accent_tone === "wine" ? "wine" : "white"', "accentTone: adapter.accent_tone", "accent"),
    ("Prefs.qml", 'launcherStyle: "daily"', "launcherStyle: adapter.launcher_style", "accent"),
    ("SettingsCatalog.qml", "if (Theme.mxBleed && (key", "if (false && (key", "accent"),
    ("MbPool.qml", "active: p._inked || p._rim", "active: p._inked", "contrast"),
    ("Theme.qml", "mx && (highContrast || Prefs.themeBleed)", "mx && !highContrast && Prefs.themeBleed", "contrast"),
)


def main():
    found = read_problems(REPO)
    ok(not found, "the pages, Help, Reader, the guide and the update page hold nothing of an older look", found)
    if not shutil.which("qs"):
        ok(False, "qs is not installed, so Prefs could not be loaded"); return
    for saved in (None, "white", "wine") + OLD_ACCENTS:
        p = accent_problems(REPO, saved)
        ok(not p, "settings with accent %s: the shell runs on %s, and search offers no older look" % (saved or "never chosen", "wine" if saved == "wine" else "white"), p)
    p = contrast_problems(REPO)
    ok(not p, "High contrast is the same look in black, white and strong greys", p)
    for name, now, old, which in PLANTS:
        with tempfile.TemporaryDirectory(prefix="t0209-plant-") as d:
            root = Path(d); shutil.copytree(REPO / "quickshell", root / "quickshell", ignore=shutil.ignore_patterns("__pycache__", "tests"))
            (root / "docs").mkdir(); shutil.copy(REPO / "docs/UPGRADING.md", root / "docs")
            f = root / "quickshell" / name; t = f.read_text(encoding="utf-8")
            if now not in t: ok(False, "%s: the line to plant in is there (%s)" % (name, now)); continue
            f.write_text(t.replace(now, old), encoding="utf-8")
            p = read_problems(root) if which == "read" else accent_problems(root, "orchid") if which == "accent" else contrast_problems(root)
            ok(p and not p[0].startswith("Prefs did not load"), "%s with the old value back is caught (%s)" % (name, (p or ["nothing"])[0][:90]))


main()
print("%d failed" % bad)
sys.exit(1 if bad else 0)
