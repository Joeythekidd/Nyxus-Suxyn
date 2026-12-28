#!/usr/bin/env python3
"""T-0317, T-0319, T-0324: the still ASCII sky behind the corner of a window, a Settings room and a Settings page
(AppCornerArt.qml, appkit/CornerArt.js, appkit/CornerArtPlaces.js, AppWindow.qml, Settings.qml, SetPage.qml).

1. the pictures    all 28 pieces of CornerArt.js draw something, the same thing every time, in characters it has dots for;
                   what stands in front of a picture takes exactly the characters under it (and a margin) away; every
                   piece stands whole in its corner, about as large as the moon in Files; the constellation is whole at any
                   height, and a place with no size yet cannot hang it. The tables: curated luxury mix of 6 signature app
                   windows beside Files, 6 main Settings rooms and 12 signature sub-pages, with no two neighbours the same.
2. the source      it is decoration: no pointer, key or focus handler, nothing that animates or repeats, no typeface, no
                   WeakSet; sweep() guards teardown; Files keeps its own numbers; the working and utility windows have none;
                   the pages' files are not touched.
3. the real windows, in sealed rooms (t0265_room.py): Files has its moon as it was; each of the six curated windows, six
                   curated rooms and twelve signature pages shows its piece with not one character under a word or a control,
                   not for one drawn frame while a page fills in; the ROWS that are really painted are counted, in the
                   picture's own cells and again on a photograph of the window (a tall canvas with a strip of the title bar on
                   it is a fault); it stays so narrow and wide; standing there, with live figures on it, a window is not painted
                   or looked over again; the constellation stands between the last entry of the index and the line at its
                   foot, and is gone where there is no room; omitted utility apps, rooms and pages cleanly have no art;
                   `sky_art: false` and high contrast draw none.

Run: python3 -B tests/test_t0317_corner_art.py [pictures|source|windows] [QUICKSHELL FOLDER]
     exit 0 all right, 1 a fault, 77 the real windows could not be opened here (no qs, cage or node)
"""
import fcntl, json, os, pathlib, re, shutil, subprocess, sys, tempfile
from concurrent.futures import ThreadPoolExecutor

HERE = pathlib.Path(__file__).resolve().parent
args = [a for a in sys.argv[1:] if a not in ("pictures", "source", "windows")]
QS = pathlib.Path(args[0]).resolve() if args else HERE.parent
want = {a for a in sys.argv[1:] if a in ("pictures", "source", "windows")} or {"pictures", "source", "windows"}
sys.path.insert(0, str(HERE))
bad, skipped = 0, []


def ok(cond, what, more=""):
    global bad
    if not cond:
        bad += 1
        print("FAIL", what, str(more)[:600])
    return cond


JS = (QS / "appkit/CornerArt.js").read_text()
ART = (QS / "AppCornerArt.qml").read_text()
PLACES = (QS / "appkit/CornerArtPlaces.js").read_text()
WIN = (QS / "AppWindow.qml").read_text()
CAT = (QS / "SettingsCatalog.qml").read_text()


def bare(src):
    src = re.sub(r"/\*[\s\S]*?\*/", "", src)
    return re.sub(r"(?m)(^|[^:\"'])//[^\n]*", r"\1", src)


# the catalogue, as it is written: the rooms with their pages, and every page's key and file
ROOM_PAGES = {m.group(1): re.findall(r'"([a-z_-]+)"', " ".join(re.findall(r"keys: \[([^\]]*)\]", m.group(2))))
              for m in re.finditer(r'\{ id: "(\w+)",([\s\S]*?)\] \}(?=,|\n    \])', CAT[:CAT.index("consoleCategories: [")])}
PAGE_FILE = {}
PAGE_CAT = {}
for m in re.finditer(r'key: "([a-z_-]+)"((?:(?!key: ")[\s\S])*?)page: "([^"]*)"', CAT):
    PAGE_FILE[m.group(1)] = m.group(3)
    PAGE_CAT[m.group(1)] = re.search(r'cat: "(\w+)"', m.group(2)).group(1)


# ---- 1. the pictures --------------------------------------------------------------------------------------------------
if "pictures" in want:
    if not shutil.which("node"):
        skipped.append("pictures (no node)")
    else:
        prog = JS.split("\n", 1)[1] + r"""
const out = {};
for (const p of PIECES) {
    const o = { piece: p, cols: 60, rows: 18, cw: CW, ch: CH, cx: 210, cy: 100, r: 70, seed: 3 };
    const a = grid(o), b = grid(o);
    const far = grid(Object.assign({}, o, { cx: 5000, cy: 5000 }));          // the piece is nowhere near: only the stars
    out[p] = { ink: inked(a), same: JSON.stringify(a.g) === JSON.stringify(b.g) && JSON.stringify(a.c) === JSON.stringify(b.c),
               glyphs: a.g.every(v => Number.isInteger(v) && v >= 0 && v <= 10), colours: a.c.every(v => Number.isInteger(v) && v >= 0 && v <= 12),
               farInk: inked(far), len: a.g.length };
}
// what stands in front takes the characters under it away, with its margin, and no others
const o = { piece: "giant", cols: 60, rows: 18, cw: CW, ch: CH, cx: 210, cy: 100, r: 140, seed: 3 };
const whole = grid(o), cut = grid(o), q = { x: 140, y: 44, w: 70, h: 33 }, pad = 4;
blank(cut, [q, null, { x: 0, y: 0, w: 0, h: 9 }], pad);
let wrong = 0, taken = 0;
for (let row = 0; row < 18; row++) for (let col = 0; col < 60; col++) {
    const i = row * 60 + col, x0 = col * CW, y0 = row * CH;
    const under = x0 + CW > q.x - pad && x0 < q.x + q.w + pad && y0 + CH > q.y - pad && y0 < q.y + q.h + pad;
    if (under) { if (cut.g[i] !== 0) wrong++; if (whole.g[i] !== 0) taken++; }
    else if (cut.g[i] !== whole.g[i]) wrong++;
}
out._blank = { wrong, taken, under: inkedIn(cut, q), before: inkedIn(whole, q) };
// the painter: every stroke inside the picture, and as many characters as the grid has
const rects = []; let styles = 0;
const g = { set fillStyle(v) { styles++; if (typeof v !== "string" || !v) throw new Error("no colour"); }, fillRect(x, y, w, h) { rects.push([x, y, w, h]); } };
const cols = [""]; for (let k = 1; k <= 12; k++) cols.push("rgba(" + k + ",0,0,1)");
paint(g, whole, cols, 1);
out._paint = { n: rects.length, styles, inside: rects.every(r => r[0] >= 0 && r[1] >= 0 && r[0] + r[2] <= 60 * CW && r[1] + r[3] <= 18 * CH && r[2] >= 1 && r[3] === 1) };
out._dots = { n: DOTS.length, rows: DOTS.every(d => d.length === 7 && d.every(b => b >= 0 && b < 32)), blank: DOTS[0].every(b => b === 0),
              more: DOTS.slice(1).every(d => d.some(b => b > 0)), glyphs: GLYPHS.length, cell: [CW, CH] };
// how each piece stands in its corner: whole, and of one measure
out._fit = {};
for (const p of PIECES) {
    const f = fit(p), a = grid({ piece: p, cols: FIT_W / CW | 0, rows: FIT_H / CH | 0, cw: CW, ch: CH, cx: FIT_W + f.x, cy: f.y, r: f.r, flat: f.flat, gate: 2 });
    let x0 = 999, x1 = -1, y0 = 999, y1 = -1, strong = 0;
    a.g.forEach((v, i) => { if (v <= 0) return; const c = i % a.cols, r = i / a.cols | 0; x0 = Math.min(x0, c); x1 = Math.max(x1, c); y0 = Math.min(y0, r); y1 = Math.max(y1, r); if (v >= 6) strong++; });
    let edge = 0;                                  // bright characters on the very edge of the ground: the piece would be cut there
    a.g.forEach((v, i) => { const c = i % a.cols, r = i / a.cols | 0; if (v >= 7 && (c === 0 || r === 0 || c === a.cols - 1)) edge++; });
    out._fit[p] = { ink: inked(a), strong, w: (x1 - x0 + 1) * CW, h: (y1 - y0 + 1) * CH, edge, sum: a.g.join("") };
}
out._swirl = [0.3, 0.8, 1.6, 2.1].map(flat => {      // the index's constellation, low to open: all thirteen stars, none cut off
    const h = Math.ceil(100 * 0.46 * flat * 2 + 16), a = grid({ piece: "constellation", cols: 224 / CW | 0, rows: Math.ceil(h / CH), cw: CW, ch: CH, cx: 112, cy: h / 2, r: 100, flat, gate: 2 });
    return a.g.filter(v => v >= 5).length;
});
for (const bad of [Infinity, NaN, 0, -3, 1e9]) grid({ piece: "constellation", cols: 32, rows: 9, cw: CW, ch: CH, cx: 100, cy: 40, r: 1, flat: bad });      // must come back
for (const bad of [Infinity, NaN, 0, -3]) grid({ piece: "constellation", cols: 32, rows: 9, cw: CW, ch: CH, cx: 100, cy: 40, r: bad, flat: 1 });
const t0 = Date.now(); for (let k = 0; k < 20; k++) grid({ piece: "planet", cols: 90, rows: 17, cw: CW, ch: CH, cx: 300, cy: 90, r: 60, seed: k });
const moon = grid({ piece: "crescent", cols: 90, rows: 14, cw: CW, ch: CH, cx: 452, cy: 146, r: 144, seed: 3, stars: 0.968 });
out._files = require("crypto").createHash("sha256").update(JSON.stringify([moon.g, moon.c])).digest("hex");
out._ms = (Date.now() - t0) / 20;
console.log(JSON.stringify(out));
"""
        r = subprocess.run(["node", "-"], input=prog, capture_output=True, text=True, timeout=120)
        if ok(r.returncode == 0, "CornerArt.js runs", r.stderr):
            d = json.loads(r.stdout)
            pieces = [k for k in d if not k.startswith("_")]
            ok(d["_files"] == "0b78985863f4b5bc9967739151493be8b8320dae194ae464185de0889385021b", "the moon of Files is, character for character, the one the owner approved", d["_files"])
            first = ["moon", "half", "crescent", "planet", "giant", "eclipse", "blackhole", "galaxy", "comet", "meteors", "constellation", "stars"]
            later = ["nebula", "binary", "pulsar", "supernova", "cluster", "asteroids", "horizon", "ringmoon", "twins", "spiral", "wormhole", "quasar", "pillars", "corona", "orbits", "aurora"]
            ok(pieces == first + later, "the twenty-eight pieces: the first twelve and sixteen more", pieces)
            for p, v in d["_fit"].items():
                if p == "stars":
                    continue
                low = 60 if p in ("meteors", "asteroids", "comet") else 100
                ok(low <= v["h"] <= 190 and 100 <= v["w"] <= 420, p + ": in its corner about as large as the moon in Files", {k: v[k] for k in ("w", "h")})
                ok(v["ink"] >= 45 and v["strong"] >= 7, p + ": enough of it to see", {k: v[k] for k in ("ink", "strong")})
                ok(v["edge"] <= 3, p + ": it stands whole, not cut off by the edge of its ground", v["edge"])
            ok(len({v["sum"] for v in d["_fit"].values()}) == 28, "twenty-eight different pictures")
            ok(min(d["_swirl"]) >= 11, "the constellation keeps its stars from low to wide open", d["_swirl"])
            for p in pieces:
                v = d[p]
                ok(v["same"], p + ": the same picture every time")
                ok(v["glyphs"] and v["colours"] and v["len"] == 60 * 18, p + ": every cell a character it has dots for", v)
                ok(v["ink"] > v["farInk"] + (8 if p in ("constellation", "meteors", "comet") else 40) or p == "stars", p + ": the piece itself is drawn", v)
                ok(0 < v["farInk"] < 60 * 18 * 0.08, p + ": few stars, never a sheet of them", v)
            b = d["_blank"]
            ok(b["wrong"] == 0 and b["under"] == 0 and b["taken"] > 20 and b["before"] > 10, "what stands in front takes its own characters and no others", b)
            pt = d["_paint"]
            ok(pt["inside"] and pt["n"] > 500 and pt["styles"] <= 12, "the painter stays inside the picture, one colour at a time", pt)
            dots = d["_dots"]
            ok(dots == {"n": 11, "rows": True, "blank": True, "more": True, "glyphs": 11, "cell": [7, 11]}, "eleven characters of 5 x 7 dots", dots)
            ok(d["_ms"] < 60, "a picture is made in a moment (it is made once)", d["_ms"])

        # the tables (T-0324 curated luxury mix)
        r = subprocess.run(["node", "-"], input=PLACES.split("\n", 1)[1] + "\nconsole.log(JSON.stringify({ WINDOWS, ROOMS, PAGES }));", capture_output=True, text=True, timeout=30)
        if ok(r.returncode == 0, "CornerArtPlaces.js runs", r.stderr):
            t = json.loads(r.stdout)
            names = set(re.search(r"var PIECES = \[([^\]]*)\]", JS).group(1).replace('"', "").replace(" ", "").replace("\n", "").split(","))
            rows = [(k, key, v) for k, m in t.items() for key, v in m.items()]
            ok(all(v["piece"] in names and set(v) <= {"piece", "seed", "dx", "dy", "k"} for _, _, v in rows), "every row names a piece there is", [x for x in rows if x[2]["piece"] not in names])
            ok(all(abs(v.get("dx", 0)) <= 200 and abs(v.get("dy", 0)) <= 40 and 0.8 <= v.get("k", 1) <= 1.25 for _, _, v in rows), "none is moved far or made much larger or smaller")
            want_wins = {"nyxus-control", "nyxus-calendar", "nyxus-clock", "nyxus-store", "nyxus-weather", "nyxus-sysmon-gtk"}
            want_rooms = {"", "system", "network", "personal", "updates", "about"}
            want_pages = {"about", "updates", "display", "storage", "network", "datetime", "power", "bluetooth", "sound", "security", "app-terminal", "app-weather"}
            ok(set(t["WINDOWS"]) == want_wins and len({v["piece"] for v in t["WINDOWS"].values()}) == 6 and "nyxus-files" not in t["WINDOWS"],
               "six curated signature windows beside Files, each its own piece", sorted(set(t["WINDOWS"]) ^ want_wins))
            ok(set(t["ROOMS"]) == want_rooms and want_rooms <= ({""} | set(ROOM_PAGES)),
               "six curated main Settings rooms", sorted(set(t["ROOMS"]) ^ want_rooms))
            ok(len({v["piece"] for v in t["ROOMS"].values()}) == 6, "every curated room has a piece no other room has")
            ok(set(t["PAGES"]) == want_pages and want_pages <= set(PAGE_FILE),
               "twelve curated signature Settings sub-pages", sorted(set(t["PAGES"]) ^ want_pages))
            for room in ROOM_PAGES:
                mine = [k for k in t["PAGES"] if PAGE_CAT[k] == room]
                had = [t["PAGES"][k]["piece"] for k in mine]
                ok(len(set(had)) == len(had), room + ": no two of its curated pages have the same piece", sorted(zip(had, mine)))
                if room in t["ROOMS"]:
                    ok(t["ROOMS"][room]["piece"] not in had, room + ": no curated page has its room's piece", t["ROOMS"][room]["piece"])
            seeds = [v["seed"] for _, _, v in rows]
            ok(len(set(seeds)) == len(seeds), "every curated place has stars of its own")

# ---- 2. the source ----------------------------------------------------------------------------------------------------
if "source" in want:
    art = bare(ART)
    for word in ("TapHandler", "MouseArea", "HoverHandler", "DragHandler", "WheelHandler", "PointHandler", "Keys.", "Shortcut",
                 "activeFocusOnTab:", "focus: true", "forceActiveFocus", "Animation", "Behavior on", "FrameAnimation", "repeat:",
                 "running: true", "font.", "Text {", "ShaderEffect", "layer.enabled", "Process", "FileView", "WeakSet", "WeakMap"):
        ok(word not in art, "AppCornerArt.qml has no " + word)
    ok(re.search(r"\n    enabled: false\n", art), "it takes no pointer and no key: enabled: false")
    ok("Accessible.ignored: true" in art, "assistive technology does not hear of it")
    ok("!Theme.highContrast" in art, "high contrast draws none of it")
    ok(art.count("Timer {") == 2 and "id: settle; interval: Theme.durBase; onTriggered: cv.requestPaint()" in art and "onTriggered: art.look()" in art, "two timers, both one shot: one paints, one looks over what is in front")
    ok(art.count("cv.requestPaint()") == 4, "painted from a change of the picture or of what is in front, nowhere else", art.count("cv.requestPaint()"))
    ok("target: art.pending ? art.Window.window : null; function onAfterAnimating() { art.sweep(); }" in art and "opacity: art.stale ? 0 : 1" in art,
       "what moved onto the picture is taken out of it before the next frame, and a picture that is not painted again yet is not shown; the frames are listened to only then")
    ok('if (!art || typeof art.takeOut !== "function") return;' in art, "sweep() guards teardown so Qt.callLater on a destroyed page cannot throw")
    ok(art.count("lookSoon.start()") == 1 and "lookSoon.restart" not in art, "a look is started by a change (ask), nowhere else")
    ok(not re.search(r"#[0-9A-Fa-f]{6}\b", art) and "Theme.wineLine" in art and "Theme.meterCopper" in art, "its colours are the theme's")

    win = bare(WIN)
    chrome, sky = win.index("\n    ColumnLayout {"), win.index("\n    AppCornerArt {")
    ok(sky > chrome and win.rstrip().endswith("}") and win[sky:].count("\n    }\n") == 1 and win[sky:].rstrip().endswith("}\n}"),
       "the sky is the LAST child of the window: nothing before it changed its place")
    ok(re.search(r"\n    ColumnLayout \{\n        id: chrome\n        z: 1\b", win), "the chrome stands over it")
    for cover in ("ttl", "subTtl", "helpBtn", "minBtn", "maxBtn", "closeBtn", "markBox"):
        ok(re.search(r"covers: skyArt\.own \? \[[^\]]*\b%s\b" % cover, win), "the title bar's %s is in front of Files' moon" % cover)
    ok("over: skyArt.place ? chrome : null" in win and re.search(r"ColumnLayout \{\s+id: chrome\b", win), "in every other window the whole chrome and content is looked over")
    # Files is the measure: its own numbers, letter for letter, and the only row in AppWindow
    ok('"nyxus-files":      { piece: "crescent",  side: "right", w: 630, x: 452, y: 146, r: 144, seed: 3, stars: 0.968 }' in win, "Files has the numbers the owner approved")
    table = win[win.index("readonly property var skyOf: ({"):win.index("})", win.index("readonly property var skyOf: ({"))]
    ok(table.count("piece:") == 1, "every other window's row is in CornerArtPlaces.js")
    down = int(re.search(r"readonly property int skyDown: (\d+)", win).group(1))
    ok(155 <= down <= 195, "a window's picture is as tall as Files' and no strip of the title bar", down)
    for none in ("nyxus-editor", "nyxus-mail", "nyxus-viewer", "nyxus-media", "nyxus-screenshot", "nyxus-condition", "nyxus-clipboard",
                 "nyxus-reader", "nyxus-help", "nyxus-notes", "nyxus-archive", "nyxus-calculator"):
        ok('"%s"' % none not in table + PLACES, none + " is a working/utility window: no picture")
    ok('SettingsStore.value("sky_art", true) !== false' in win, "sky_art: false switches every picture off")
    files = bare((QS / "Files.qml").read_text())
    ok(all(w in files for w in ("skyFloor: win.headerH + win.edge + body.y + body.skyFloor", "skyCovers: body.skyCovers", "skyKey: body.skyKey")),
       "Files says how far down its moon shows and what is in front of it")
    ok(re.search(r"^AppCornerArt\s+1\.0\s+AppCornerArt\.qml$", (QS / "qmldir").read_text(), re.M), "AppCornerArt is in qmldir")
    # Settings: nothing in the header, the constellation at the foot of the index, a piece in every room
    sett = bare((QS / "Settings.qml").read_text())
    head = sett[sett.index("id: headStrip"):sett.index("id: pageHost")]
    ok("CornerArt" not in head and "skyArt" not in head, "Settings: no picture in the header, nothing above a page's own")
    side = sett[sett.index("id: sidebar"):sett.index("id: headStrip")]
    ok(side.count("AppCornerArt {") == 1 and sett.count("AppCornerArt {") == 2, "Settings: one constellation in the index, and one kind of piece for the rooms", (side.count("AppCornerArt {"), sett.count("AppCornerArt {")))
    sky = side[side.index("AppCornerArt {"):]
    ok('"constellation"' in sky and "navFlick.y + navCol.height" in sky and "footLine.y" in sky and "skyLeast" in sky, "it stands between the last entry and the line at the foot, or not at all")
    ok(side.index("AppCornerArt {") > side.index("id: footLine"), "it is the index's last child: nothing before it changed its place")
    ok('readonly property bool skyOn: SettingsStore.value("sky_art", true) !== false' in sett and "win.skyOn &&" in sky, "sky_art: false switches it off")
    ok("component RoomSky: AppCornerArt {" in sett and "win.skyOn && CornerArtPlaces.ROOMS[room]" in sett, "a room's piece comes from the table, and sky_art: false switches it off")
    ok(re.search(r'RoomSky \{[^}]*room: "";[^}]*over: homeCol', sett) and re.search(r"RoomSky \{[^}]*room: win\.currentCategory;[^}]*over: landCol", sett), "Home and every landing have one")
    # the pages: one piece in the page scaffold, no page file is touched
    setp = bare((QS / "SetPage.qml").read_text())
    ok("CornerArtPlaces.PAGES[e.key]" in setp, "a page's piece comes from the table by its key")
    ok(setp.count("AppCornerArt {") == 1 and re.search(r"AppCornerArt \{\s+id: pageSky\s+z: -1\b", setp), "the scaffold has one picture, under the page's own things")
    ok(setp.index("id: pageSky") < setp.index("id: frame\n"), "declared before the column: nothing of the page changed its place")
    ok('SettingsStore.value("sky_art", true) !== false' in setp, "sky_art: false switches the pages' pictures off too")
    ok("WeakSet" not in setp and "WeakSet" not in sett, "no WeakSet: Qt 6.12 dies in it once an item is destroyed")
    mine = set(re.findall(r"(?m)^    (?:readonly )?property \w+ (sky\w*)\b", setp)) | set(re.findall(r"(?m)^    function (sky\w*)\(", setp))
    ok(all(f == "" or (QS / f).is_file() for f in PAGE_FILE.values()), "every page of the catalogue has its file")
    ok(mine == {"skyRow", "skyItem"}, "the scaffold's own names are read", sorted(mine))
    for f in sorted(QS.glob("SetPage?*.qml")):
        text = bare(f.read_text())
        ok("AppCornerArt" not in text, f.name + " is not touched: the picture comes from the scaffold")
        # a page is a SetPage: a property or function of the same name in a page would take the scaffold's place there
        theirs = set(re.findall(r"\bproperty [\w<>.]+ (sky\w*)\b", text)) | set(re.findall(r"\bfunction (sky\w*)\(", text))
        ok(not (theirs & mine), f.name + " has no property or function of the scaffold's names", sorted(theirs & mine))

# ---- 3. the real windows ----------------------------------------------------------------------------------------------
if "windows" in want:
    import t0265_room as R  # noqa: E402

    # A second opinion on what is in front, that shares nothing with AppCornerArt's own: every word on the window, where its
    # letters are, and everything the Tab key stops at that is a button's height, cut to what a clipping parent lets through.
    # -> [how many characters of the art `a` stand under one of them, how many of them stand in the art's band, the first found]
    UNDER = r"""(function (a) {
        if (!a || !a.painted) return [0, 0, ''];
        var p = a.painted, n = 0, near = 0, first = '';
        function ink(x0, y0, x1, y1) { var k = 0; for (var r = Math.max(0, Math.floor(y0 / p.ch)); r < Math.min(p.rows, Math.ceil(y1 / p.ch)); r++)
            for (var c = Math.max(0, Math.floor(x0 / p.cw)); c < Math.min(p.cols, Math.ceil(x1 / p.cw)); c++) if (p.g[r * p.cols + c] > 0) k++; return k; }
        (function w(it, X0, Y0, X1, Y1) {
            if (!it || it === a || it.visible === false || it.opacity === 0) return;
            var q = a.mapFromItem(it, 0, 0, it.width, it.height), word = typeof it.text === 'string' && it.contentWidth !== undefined && it.text.trim() !== '';
            var stop = it.activeFocusOnTab === true && it.height <= 48;
            if ((word || stop) && it.width > 0 && it.height > 0) {
                var x = q.x, wide = q.width;
                if (word && !stop && it.contentWidth < wide) {
                    if (it.horizontalAlignment === Text.AlignRight) x += wide - it.contentWidth; else if (it.horizontalAlignment === Text.AlignHCenter) x += (wide - it.contentWidth) / 2;
                    wide = it.contentWidth;
                }
                var x0 = Math.max(X0, x), y0 = Math.max(Y0, q.y), x1 = Math.min(X1, x + wide), y1 = Math.min(Y1, q.y + q.height);
                if (x1 > x0 && y1 > y0 && x1 > 0 && y1 > 0 && x0 < a.width && y0 < a.height) { near++; var k = ink(x0, y0, x1, y1); if (k && !first) first = String(it.text || it).slice(0, 40); n += k; }
            }
            if (it.clip === true) { X0 = Math.max(X0, q.x); Y0 = Math.max(Y0, q.y); X1 = Math.min(X1, q.x + q.width); Y1 = Math.min(Y1, q.y + q.height); }
            for (var i = 0; i < it.children.length; i++) w(it.children[i], X0, Y0, X1, Y1);
        })(win.contentItem, -1e6, -1e6, 1e6, 1e6);
        return [n, near, first];
    })"""
    PAGE_ART = "(function () { var a = null; root.walk(function (it) { if (it.looks !== undefined && it.over) a = it; }); return a; })()"
    ART = "(function (a) { return a ? { piece: a.piece, visible: a.visible, enabled: a.enabled, inked: a.inked, covered: a.covered, paints: a.paints, looks: a.looks, w: a.width, h: a.height, x: a.mapToItem(win.contentItem, 0, 0).x, y: a.mapToItem(win.contentItem, 0, 0).y, W: win.contentItem.width, H: win.contentItem.height, under: %s(a), cells: (function (p) { if (!p) return null; var out = []; for (var r = 0; r < p.rows; r++) { var c = []; for (var i = 0; i < p.cols; i++) if (p.g[r * p.cols + i] >= 3 && p.c[r * p.cols + i] < 11) c.push(i); out.push(c); } return out; })(a.painted) } : null; })(%s)"
    WIN_ART, SET_ART = ART % (UNDER, "win.skyItem"), ART % (UNDER, PAGE_ART)
    QUIET = "(function (a) { return !!a && a.paints > 0 && !a.pending && !!a.painted && (!a.over || (a.looks > 0 && Date.now() - a.lastLook > 600)); })(%s)"
    WIN_QUIET, SET_QUIET = QUIET % "win.skyItem", QUIET % PAGE_ART

    # Every frame, while the pages fill in: was a character of the shown picture under a word or a control in it?
    # afterAnimating comes when the layouts are done and right before the frame is drawn, and the art takes out then what was
    # moved onto it (`pending`): so this looks when nothing is pending, or as soon as nothing is any more.
    WATCH = ("(function () { var f = %s, o = Qt.createQmlObject('import QtQuick; Item { objectName: \"frameWatch\"; property int frames: 0; property var bad: []; property var known: null; property var fn: null }', win.contentItem);"
             " o.fn = function () { var a = %s; if (!a) return; if (o.known !== a) { o.known = a; a.pendingChanged.connect(function () { if (o && o.fn && a && !a.pending) o.fn(); }); }"
             " if (a.pending || !a.painted || a.stale) return; o.frames++; var u = f(a); if (u[0] > 0) { var b = o.bad.slice(); b.push([win.currentCategory, a.piece, u[0], u[2]]); o.bad = b; } };"
             " win.contentItem.Window.window.afterAnimating.connect(function () { if (o && o.fn) o.fn(); }); return true; })()" % (UNDER, PAGE_ART))
    WATCHED = "(function (o) { return o ? [o.frames, o.bad.length, o.bad.slice(0, 5)] : null; })(root.named('frameWatch'))"

    def run_of(n):                                    # the longest run of True
        best = here = 0
        for x in n:
            here = here + 1 if x else 0
            best = max(best, here)
        return best

    def seen_rows(o, shot):
        """the rows of `o` that are to be seen on the photograph: where at least three characters of the piece stand and most
        of them are lit. -> [True or False per row], or None when there is no way to look (no PIL)"""
        try:
            from PIL import Image
        except ImportError:
            return None
        im = Image.open(shot).convert("RGB")
        top, px, rows = im.height - round(o["H"]), im.load(), []      # the compositor's own title bar stands over the window
        for r, cols in enumerate(o["cells"]):
            lit = 0
            for c in cols:
                x0, y0 = round(o["x"]) + c * 7, top + round(o["y"]) + r * 11
                if any(px[x, y][0] > 95 and px[x, y][0] > px[x, y][2] + 12 for x in range(x0, min(im.width, x0 + 6)) for y in range(y0, min(im.height, y0 + 8))):
                    lit += 1
            rows.append(len(cols) >= 3 and lit >= 0.6 * len(cols))
        return rows

    SHOTS = pathlib.Path(tempfile.mkdtemp(prefix="t0317-shots-", dir=os.environ.get("TMPDIR")))

    def room(app, opened, steps, settings=None, secs=80):
        r = R.Room(QS, app=app, opened=opened)
        try:
            if settings is not None:
                d = r.home / ".config/nyxus"
                d.mkdir(parents=True, exist_ok=True)
                (d / "settings.json").write_text(json.dumps(settings))
            said = r.run(steps, secs=secs, lock=False)
            return {k: v.get("got") for k, v in said.items()}, r.done(), r.errors(), r.log[-1200:]
        finally:
            r.close()

    def step(n, get, until=None, **more):
        return dict({"n": n, "get": get, "hold": 700, "quiet": True, "most": 12000}, **({"until": until} if until else {}), **more)

    # the curated windows with a piece: file, what opens it, its size, its piece
    APPS = [("Hardware", "hardwareOpen", "1180x948", "giant"), ("CalendarApp", "calendarOpen", "1020x640", "moon"), ("ClockApp", "clockAppOpen", "980x640", "half"),
            ("Store", "storeOpen", "1180x760", "planet"), ("Weather", "weatherOpen", "1020x880", "eclipse"), ("Sysmon", "sysmonOpen", "1200x780", "blackhole")]
    OMITTED_APPS = [("Editor", "editorOpen", "1120x740"), ("Reader", "readerOpen", "1160x760"), ("Help", "helpOpen", "1020x720"),
                    ("Notes", "notesOpen", "960x640"), ("Archive", "archiveOpen", "880x620"), ("Calculator", "calculatorOpen", "400x720")]
    OFF = (("sky_art: false", {"schema_version": 5, "sky_art": False}), ("high contrast", {"schema_version": 5, "high_contrast": True}))
    ROOM_IDS = ["", "system", "network", "personal", "updates", "about"]
    KEYS = ["about", "updates", "display", "storage", "network", "datetime", "power", "bluetooth", "sound", "security", "app-terminal", "app-weather"]
    OMITTED_ROOMS = ["devices", "apps", "accounts", "time", "privacy", "developer"]
    OMITTED_PAGES = ["wallpaper", "appearance", "keyboard", "backup", "hardware", "health", "access"]
    WALKS = 3
    NO_PAGE_ART = "(function () { var n = 0; root.walk(function (it) { if (it !== win.skyItem && it.looks !== undefined && (it.visible || it.inked > 0)) n++; }); return n; })()"
    OPEN_SET = {"n": "open", "size": "1280x880", "hold": 1500, "until": "win.visible", "quiet": True}
    jobs = {"files": ("Files", "Bus.filesOpen = true", [
        step("open", WIN_ART, WIN_QUIET, size="1180x760", hold=1500, shot=str(SHOTS / "Files-open.png")), step("rest", WIN_ART, hold=2500),
        step("narrow", WIN_ART, size="900x600", hold=1500), step("wide", WIN_ART, size="1400x860", hold=1500)])}
    for f, flag, size, piece in APPS:
        w, h = map(int, size.split("x"))
        jobs[f] = (f, "Bus.%s = true" % flag, [step("open", WIN_ART, WIN_QUIET, size=size, hold=1800, shot=str(SHOTS / (f + "-open.png"))), step("settled", WIN_ART, WIN_QUIET.replace("> 600", "> 2600"), hold=2500), step("rest", WIN_ART, "!win.skyItem.pending", hold=9000),
                                               step("wide", WIN_ART, WIN_QUIET, size="%dx%d" % (w + 180, h + 60), hold=1500, shot=str(SHOTS / (f + "-wide.png")))])
    for f, flag, size in OMITTED_APPS:
        jobs["omit-" + f] = (f, "Bus.%s = true" % flag, [step("open", "[win.skyItem.piece, win.skyItem.visible, win.skyItem.inked]", size=size, hold=1200, until="win.visible")])
    # Calendar's bar gives the moon its room out of what the words leave: in no view is the name of the days on screen cut
    CUT = ("(function () { var n = 0, cut = '', m = Qt.createQmlObject('import QtQuick; TextMetrics { }', win.contentItem); root.walk(function (it) { if (typeof it.text !== 'string' || it.truncated === undefined"
           " || it.font.pixelSize !== Theme.tTitle || it.text.indexOf(win.rangeText) !== 0) return; n++; m.font = it.font; m.text = it.text.split(String.fromCharCode(0x9c)).pop(); if (it.width + 1 < m.advanceWidth) cut = m.text + ' in ' + it.width; }); return [n, cut]; })()")
    jobs["views"] = ("CalendarApp", "Bus.calendarOpen = true", [x for v in ("week", "day", "year", "agenda", "month") for x in (
        step(v, WIN_ART, WIN_QUIET, js="win.view = '%s'" % v, size="1020x640", hold=1200), step(v + " words", CUT, hold=100))])
    places = [("room:" + r, "win.openCategory(%s)" % json.dumps(r)) for r in ROOM_IDS] + [("page:" + k, "win.openKey(%s)" % json.dumps(k)) for k in KEYS]
    for n in range(WALKS):
        jobs["walk%d" % n] = ("Settings", "Bus.settingsOpen = true", [OPEN_SET, step("watch", WATCH, hold=50)] + [step(name, SET_ART, SET_QUIET, js=js) for name, js in places[n::WALKS]] + [step("frames", WATCHED, hold=50)])
    # Omitted rooms & pages cleanly have no corner art (also checks transition from a room with art to one without)
    omit_places = [("room:" + r, "win.openCategory(%s)" % json.dumps(r)) for r in OMITTED_ROOMS] + [("page:" + k, "win.openKey(%s)" % json.dumps(k)) for k in OMITTED_PAGES]
    jobs["omit-set"] = ("Settings", "Bus.settingsOpen = true",
        [OPEN_SET, step("from-system", SET_ART, SET_QUIET, js="win.openCategory('system')", hold=900)]
        + [step(name, NO_PAGE_ART, js=js, hold=700) for name, js in omit_places])
    # a line at the left of the picture (its page's own name for the checks it made) that becomes much longer
    GROW = ("(function () { var a = %s, best = null, near = 1e9; root.walk(function (it) { if (typeof it.text !== 'string' || it.contentWidth === undefined || it.text.length < 2 || !it.visible) return; "
            "var q = a.mapFromItem(it, 0, 0, it.width, it.height); if (q.y > 20 && q.y < 150 && q.x > -400 && q.x < 60 && Math.abs(q.x + 60) < near) { near = Math.abs(q.x + 60); best = it; } }); "
            "if (!best) return false; best.elide = Text.ElideNone; best.width = 420; best.text = 'words that were not here before, right across the picture of the sky'; return true; })()" % PAGE_ART)
    jobs["still"] = ("Settings", "Bus.settingsOpen = true", [OPEN_SET, step("side", WIN_ART), step("home", SET_ART, SET_QUIET.replace("> 600", "> 2600")),
        step("home-rest", SET_ART, SET_QUIET, hold=4000), step("datetime", SET_ART, SET_QUIET.replace("> 600", "> 2600"), js="win.openKey('datetime')", hold=2500), step("datetime-rest", SET_ART, SET_QUIET, hold=4000),
        step("about", SET_ART, SET_QUIET, js="win.openCategory('about')", hold=1500), step("grown", GROW), step("about-grown", SET_ART, SET_QUIET, hold=1200),
        step("side-rest", WIN_ART)])
    BELOW = ("(function () { var a = win.skyItem, dev = null, foot = null; root.walk(function (it) { if (it.isIndexRow === true) dev = it; if (typeof it.text === 'string' && it.text.indexOf('Nyxus Suxyn · ') === 0) foot = it; });"
             " if (!dev || !foot) return null; var y = a.mapToItem(win.contentItem, 0, 0).y; return { shown: a.visible, last: dev.label, dev: dev.mapToItem(win.contentItem, 0, dev.height).y, top: y, end: y + a.height, foot: foot.mapToItem(win.contentItem, 0, 0).y,"
             " ink: a.painted ? a.painted.g.filter(function (v) { return v > 0; }).length : 0, stars: a.painted ? a.painted.g.filter(function (v, i) { return v >= 5 && a.painted.c[i] < 11; }).length : 0, w: a.width, h: a.height, under: %s(a) }; })()" % UNDER)
    jobs["index"] = ("Settings", "Bus.settingsOpen = true", [OPEN_SET] + [step("i" + z, BELOW, size=z, hold=1300) for z in ("1200x830", "1280x1000", "1600x1170", "960x640")])
    for what, settings in OFF:
        jobs["off-files " + what] = ("Files", "Bus.filesOpen = true", [step("open", WIN_ART, size="1180x760", hold=1500, until="win.visible")], settings)
        jobs["off-clock " + what] = ("ClockApp", "Bus.clockAppOpen = true", [step("open", WIN_ART, size="980x640", hold=1500, until="win.visible")], settings)
        jobs["off-set " + what] = ("Settings", "Bus.settingsOpen = true", [OPEN_SET, step("side", WIN_ART),
            step("room", "(function () { var n = 0; root.walk(function (it) { if (it.looks !== undefined && it.inked > 0) n++; }); return n; })()", js="win.openCategory('system')", hold=1500),
            step("page", "(function () { var n = 0; root.walk(function (it) { if (it.looks !== undefined && it.inked > 0) n++; }); return n; })()", js="win.openKey('about')", hold=1500)], settings)

    # Store: with its longest status line, on a page with Back, and with Forward too, no word on the bar's left runs under the field
    LEFT = ("(function () { var f = null, far = 0, buttons = 0; root.walk(function (it) { if (it.placeholder !== undefined && String(it.placeholder).indexOf('Search apps') === 0) f = it; });"
            " if (!f) return null; var q = f.mapToItem(win.contentItem, 0, 0); root.walk(function (it) { if (typeof it.text !== 'string' || it.contentWidth === undefined || it.text === '') return;"
            " var p = it.mapToItem(win.contentItem, 0, 0); if (p.y > 60 && p.y < q.y + f.height && p.x > 230 && p.x < q.x) far = Math.max(far, p.x + Math.min(it.width, it.contentWidth)); });"
            " return [far, q.x, f.width]; })()")
    LONG = "win.status = 'A status line that is as long as one of them can be, longer than its place, so it ends in dots'"
    jobs["storebar"] = ("Store", "Bus.storeOpen = true", [step("open", LEFT, WIN_QUIET, js=LONG, size="1180x760", hold=1500), step("back", LEFT, js="win.go('installed'); " + LONG, hold=900),
        step("fwd", LEFT, js="win.go('updates'); win.back(); " + LONG, hold=900), step("wide", LEFT, js=LONG, size="1500x860", hold=1200)])

    # the machine's one heavy lock is held once for all of them, and four rooms run in it at a time
    lockp = pathlib.Path(os.environ.get("NYX_HEAVY_LOCK", str(pathlib.Path.home() / ".nyx-test" / "heavy.lock")))
    lockp.parent.mkdir(parents=True, exist_ok=True)
    with open(lockp, "w") as lk:
        fcntl.flock(lk, fcntl.LOCK_EX)
        first = room(*jobs["files"])
        if first[0]:
            with ThreadPoolExecutor(int(os.environ.get("ROOMS", "6"))) as ex:
                got = dict(zip(jobs, ex.map(lambda k: first if k == "files" else room(*jobs[k]), jobs)))
    if not first[0]:
        log = first[3]
        skipped.append("windows (no window could be drawn here: " + log.strip().splitlines()[-1][:120] + ")" if log.strip() else "windows (no qs or cage)")
    else:
        for k, (said, done, errs, log) in got.items():
            ok(done and not errs, k + ": opens and walks through", errs[:3] or log)

        def clear(o, what, near=1):
            """a piece that is there, takes no pointer, and has nothing over a word or a control"""
            if not ok(isinstance(o, dict), what + ": the picture answers", o):
                return False
            ok(o["visible"] is True and o["enabled"] is False, what + ": it is shown and takes no pointer", o)
            ok(o["under"][0] == 0, what + ": not one character under a word or a control", o["under"])
            ok(o["under"][1] >= near, what + ": (there is something in front of it to look at)", o["under"])
            return True

        # Files, the measure (its picture itself is pinned in part 1)
        f = got["files"][0]
        for n in ("open", "narrow", "wide"):
            if clear(f.get(n), "Files " + n, 6):
                ok(f[n]["piece"] == "crescent" and f[n]["inked"] > 60 and 100 < f[n]["h"] < 190 and f[n]["x"] + f[n]["w"] >= f[n]["W"] - 4, "Files %s: its moon, down to the cards, in the upper right corner" % n, f[n])
        if f.get("open") and f.get("rest"):
            ok(f["rest"]["paints"] == f["open"]["paints"], "Files: standing there for 2.5 s it is not painted again", (f["open"]["paints"], f["rest"]["paints"]))

        # HOW MUCH OF IT IS PAINTED. The canvas is as tall in a window whose toolbar covers all but the title bar, so the canvas
        # says nothing: the rows with characters of the piece in them are counted, the stars left out, and looked for again on
        # the photograph. Files, the measure, has eleven, down to its cards.
        def rows_of(o, shot, what, least, unbroken):
            if not ok(o.get("cells"), what + ": the painted cells", o):
                return
            own = [len(c) >= 3 for c in o["cells"]]
            low = max([i for i, x in enumerate(own) if x], default=-1)
            ok(sum(own) >= least and run_of(own) >= unbroken, "%s: at least %d painted rows, %d of them in one piece" % (what, least, unbroken), [len(c) for c in o["cells"]])
            ok(o["y"] + (low + 1) * 11 >= 100, what + ": painted well below the title bar (56 px)", o["y"] + (low + 1) * 11)
            pic = seen_rows(o, shot) if pathlib.Path(shot).is_file() else []
            if pic is None:
                skipped.append("photographs (no PIL)") if "photographs (no PIL)" not in skipped else None
            else:
                ok(sum(pic) >= least and run_of(pic) >= unbroken, what + ": and they are to be seen on the photograph of the window", (own, pic))

        if f.get("open"):
            rows_of(f["open"], SHOTS / "Files-open.png", "Files", 11, 11)
        for a, flag, size, piece in APPS:
            for n in ("open", "wide"):
                if isinstance(got[a][0].get(n), dict):
                    full = a in ("Hardware", "CalendarApp", "Store")      # they came back once as a strip of five rows
                    rows_of(got[a][0][n], SHOTS / ("%s-%s.png" % (a, n)), a + " " + n, 10 if full else 7, 10 if full else 3)
        s = got["views"][0]
        for n in ("open", "back", "fwd", "wide"):
            o = got["storebar"][0].get(n)
            ok(o and 0 < o[0] <= o[1], "Store, %s: the words on the left of the bar end before the search field" % n, o)
        for v in ("week", "day", "year", "agenda", "month"):
            if clear(s.get(v), "Calendar, " + v, 3):
                ok(s.get(v + " words") and s[v + " words"][0] >= 1 - (v == "year") and s[v + " words"][1] == "", "Calendar, %s: the days on screen are named in full" % v, s.get(v + " words"))

        for a, flag, size, piece in APPS:
            s = got[a][0]
            for n in ("open", "wide"):
                o = s.get(n)
                if clear(o, a + " " + n, 3):
                    ok(o["piece"] == piece and o["inked"] >= 60, "%s %s: its own piece, %s, and enough of it to see" % (a, n, piece), o)
                    ok(155 <= o["h"] <= 195 and o["x"] + o["w"] >= o["W"] - 4 and o["y"] <= 4, "%s %s: in the upper right corner, as tall as Files', no strip of the title bar" % (a, n), o)
            if s.get("settled") and s.get("rest"):
                ok(s["rest"]["paints"] == s["settled"]["paints"], a + ": standing there for 9 s it is not painted again, whatever its figures do", (s["settled"]["paints"], s["rest"]["paints"]))
                # (looks that never came to rest would come every 2 s at the slowest: five in this time. Store turns its featured app every few seconds)
                ok(s["rest"]["looks"] - s["settled"]["looks"] <= 3, a + ": nor looked over again and again", (s["settled"]["looks"], s["rest"]["looks"]))

        # curated rooms and signature pages
        said = {}
        for n in range(WALKS):
            said.update(got["walk%d" % n][0])
            w = got["walk%d" % n][0].get("frames")
            if ok(w and w[0] >= 10, "walk%d: the frames were watched" % n, w):
                ok(w[1] == 0, "walk%d: in none of %d drawn frames a character under a word or a control, while the pages filled in" % (n, w[0]), w[2])
        table = json.loads(subprocess.run(["node", "-"], input=PLACES.split("\n", 1)[1] + "\nconsole.log(JSON.stringify({ ROOMS, PAGES }));", capture_output=True, text=True, timeout=30).stdout) if shutil.which("node") else None
        if os.environ.get("T0317_DUMP"):
            pathlib.Path(os.environ["T0317_DUMP"]).write_text(json.dumps(got, indent=1))
        for name, _ in places:
            kind, key = name.split(":", 1)
            o = said.get(name)
            what = "Settings, %s %s" % (kind, key or "Home")
            if clear(o, what, 0):
                if table:
                    ok(o["piece"] == table["ROOMS" if kind == "room" else "PAGES"][key]["piece"], what + ": its own piece", o["piece"])
                ok(o["inked"] >= 45, what + ": enough of it to see", o["inked"])
                ok(o["h"] == 190 and o["w"] <= 420 and o["x"] + o["w"] >= o["W"] - 100 and 40 <= o["y"] <= 70, what + ": in the upper right corner, of one size", {k: o[k] for k in ("x", "y", "w", "h", "W")})
                ok(o["paints"] <= 12, what + ": painted when it comes and when the page puts something onto it, not at every step", o["paints"])

        seen_front = sum(1 for o in said.values() if isinstance(o, dict) and o["under"][1] > 0)
        ok(seen_front >= 12, "most curated rooms/pages have words or controls in the picture's band, so the check above looked at something", seen_front)

        # omitted rooms & pages cleanly have no corner art
        oset = got["omit-set"][0]
        ok(isinstance(oset.get("from-system"), dict) and oset["from-system"].get("piece") == "orbits", "omit-set starts on curated room system (orbits)", oset.get("from-system"))
        for name, _ in omit_places:
            ok(oset.get(name) == 0, "Settings omitted %s: clean black glass, no corner art" % name, oset.get(name))

        s = got["still"][0]
        for n in ("home", "datetime"):
            if ok(s.get(n) and s.get(n + "-rest"), "Settings, %s: it stands" % n):
                ok(s[n]["paints"] == s[n + "-rest"]["paints"] and s[n + "-rest"]["looks"] - s[n]["looks"] <= 1, "Settings, %s, standing there 4 s: not painted and not looked over again" % n, (s[n], s[n + "-rest"]))
        ok(s.get("grown") is True, "a line of the page grows across the picture", s.get("grown"))
        if ok(s.get("about") and s.get("about-grown"), "About answers"):
            ok(s["about-grown"]["looks"] > s["about"]["looks"] and s["about-grown"]["under"][0] == 0, "a line that grew makes the art look again, and it is not under the longer line", (s["about"], s["about-grown"]))
            ok(s["about-grown"]["paints"] - s["about"]["paints"] <= 2, "painted again once for it, not at every step", (s["about"]["paints"], s["about-grown"]["paints"]))
        if ok(s.get("side") and s.get("side-rest"), "the constellation answers"):
            ok(s["side"]["piece"] == "constellation" and s["side"]["enabled"] is False and s["side"]["paints"] == s["side-rest"]["paints"], "the constellation is painted once, whatever page is open", (s["side"], s["side-rest"]))

        s = got["index"][0]
        for z in ("1200x830", "1280x1000", "1600x1170"):
            o = s.get("i" + z)
            if ok(isinstance(o, dict), "the index at %s answers" % z, o):
                ok(o["shown"] and o["last"] == "Developer" and o["dev"] <= o["top"] and o["end"] <= o["foot"], "%s: the constellation stands between Developer and the line at the foot" % z, o)
                ok(o["under"][0] == 0 and o["stars"] >= 10 and o["w"] >= 200, "%s: whole, as wide as the index, under no word" % z, o)
        ok(s.get("i960x640") and s["i960x640"]["shown"] is False, "960x640: no room there, so there is none", s.get("i960x640"))
        if s.get("i1200x830") and s.get("i1280x1000"):
            ok(s["i1280x1000"]["ink"] > s["i1200x830"]["ink"], "a taller window opens it further", (s["i1200x830"]["ink"], s["i1280x1000"]["ink"]))

        for what, _ in OFF:
            for k in ("off-files ", "off-clock "):
                o = got[k + what][0].get("open")
                ok(o and o["visible"] is False and o["inked"] == 0, what + ": no picture is drawn (%s)" % k.strip(), o)
            s = got["off-set " + what][0]
            ok(s.get("side") and s["side"]["visible"] is False and s.get("room") == 0 and s.get("page") == 0, what + ": none in Settings, in the index, a room or a page", s)
        for f, _, _ in OMITTED_APPS:
            o = got["omit-" + f][0].get("open")
            ok(o == ["", False, 0], f + ": clean black glass, no picture", o)

    shutil.rmtree(SHOTS, ignore_errors=True)

for s in skipped:
    print("SKIP", s)
if bad:
    print("%d fault(s)" % bad)
    sys.exit(1)
if skipped and want <= {s.split(" ")[0] for s in skipped}:
    sys.exit(77)
print("T-0317 corner art: all right" + (" (skipped: %s)" % ", ".join(skipped) if skipped else ""))
