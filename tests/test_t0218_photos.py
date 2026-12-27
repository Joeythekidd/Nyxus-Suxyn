#!/usr/bin/env python3
"""T-0218: Photos on the black glass - the reading over the library, the first view of an empty one, and a place that is one place.

  1. The filled library opens on ONE reading (PhotosLibrary's TimeBand): the newest day and the library over time. It counts
     the list the grid already holds, so its bars add up to that list; it goes by the day, the month or the year, whichever
     fits; a bar takes you to its time, with the pointer or the keys; it is the grid's first row, so it scrolls away.
  2. A library with nothing in it opens on the ways in. Nothing is looked for, and no program is started, until a key is pressed.
  3. A place shows the pictures taken there. It used to show the whole library: the view asked photos-io.py for the section
     "place", which that program does not know, so nothing was left out.
  4. Nothing is called empty before its own list has come, and scrolled pictures stay inside the grid.
  5. The head says the section's name and what is in it whole, in the black glass and in the look without it.
  6. The sheet of keys shows every key at the window's usual size (six of them used to be below its edge); in a small window the
     arrows reach them.

The real PhotosLibrary with real key events, off-screen, on a stand-in photos-io.py and in a throwaway home; and the real
photos-io.py for the filter.
Run: PYTHONDONTWRITEBYTECODE=1 python3 tests/test_t0218_photos.py     (exit 0 = PASS)
"""
import importlib.util, json, pathlib, re, shutil, sys, tempfile, traceback
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import test_audit_pack_data_safety as A  # noqa: E402  (the rooms, the real shell off-screen and the plan runner)

REPO = pathlib.Path(__file__).resolve().parent.parent
QS = REPO / "quickshell"
BODY = r"""
    property var keys: null
    function key(k) { if (!root.keys) root.keys = Qt.createQmlObject("import QtTest; TestEvent { }", pg); root.keys.keyClick(k, 0, -1); }
    function find(top, test) { var hit = null; (function walk(o, d) { if (!o || hit || d > 70) return; if (test(o)) { hit = o; return; }
        var k = o.data || o.children || []; for (var i = 0; i < k.length; i++) walk(k[i], d + 1);
        if (o.contentItem && o.contentItem !== o) walk(o.contentItem, d + 1); if (o.item && o.item !== o) walk(o.item, d + 1); })(top, 0); return hit; }
    function words() { var out = []; (function walk(o, d) { if (!o || d > 70 || o.visible === false) return;
        if (typeof o.text === "string" && o.text.length && o.font !== undefined) out.push(o.text); else if (typeof o.title === "string" && o.lineY !== undefined && o.title.length) out.push(o.title);
        var k = o.children || []; for (var i = 0; i < k.length; i++) walk(k[i], d + 1); })(pg, 0); return out; }
    // n pictures, one every `every` days, newest today: the item of photos-io.py, as far as the views read it
    function pics(n, every) { var out = [], t = new Date(); t.setHours(12, 0, 0, 0);
        for (var i = 0; i < n; i++) { var d = new Date(t.getFullYear(), t.getMonth(), t.getDate() - i * every, 12);
            out.push(["/x/" + i + ".jpg", Math.floor(d.getTime() / 1000), 1200, 800, i % 9 === 4 ? "video" : "photo", 0, "", 0, i % 2 ? "North Point" : "", "", null, null, 1000,
                      d.getFullYear() * 10000 + (d.getMonth() + 1) * 100 + d.getDate()]); }
        return out; }
    function fill(n, every) { pl.counts = { ok: true, all: n, photos: n, videos: 0, fav: 0, places: 0, placeNames: 0, albums: 0, trash: 0, roots: ["/x"] }; pl.loaded = true; pl.loading = false; pl.items = root.pics(n, every); }
    function band() { return root.find(pg, function (o) { return o.told !== undefined && o.bars !== undefined; }); }
    function calm() { return !pl.loading && !pl.scanning; }             // no answer of the stand-in is still on its way to empty the list
    function tell(step) { var b = root.band(); if (!b) { root.say(step, { band: false }); return; }
        var sum = 0, top = 0, ok = true, i; for (i = 0; i < b.bars.length; i++) { sum += b.bars[i].n; top = Math.max(top, b.bars[i].f); if (i && b.bars[i].y * 10000 + b.bars[i].m * 100 + b.bars[i].d <= b.bars[i - 1].y * 10000 + b.bars[i - 1].m * 100 + b.bars[i - 1].d) ok = false; }
        root.say(step, { band: true, by: b.step, n: b.bars.length, sum: sum, items: pl.items.length, top: top, inOrder: ok, lead: pg.grid.leadH, y: pg.grid.rows[0].t, says: b.says, right: root.recount(b) }); }
    // the same bars counted the slow way, picture by picture; and the words of each
    function recount(b) { var by = b.step === "day" ? 1 : b.step === "month" ? 100 : 10000, has = {}, i, k;
        for (i = 0; i < pl.items.length; i++) { k = Math.floor(pl.items[i][13] / by); if (!has[k]) has[k] = [0, 0]; has[k][pl.items[i][4] === "video" ? 1 : 0]++; }
        for (i = 0; i < b.bars.length; i++) { k = Math.floor((b.bars[i].y * 10000 + b.bars[i].m * 100 + b.bars[i].d) / by); var h = has[k] || [0, 0];
            if (b.bars[i].n !== h[0] + h[1] || b.holds(b.bars[i]) !== (pg.grid.countText(h[0], h[1]) || "0 photos")) return "bar " + i + ": " + b.holds(b.bars[i]) + " for " + h; delete has[k]; }
        return Object.keys(has).length === 0; }
    function head() { var big = root.find(pg, function (o) { return o.text === pl.title && o.font !== undefined && o.font.pixelSize === Theme.tDisplay; });
        var line = root.find(pg, function (o) { return o.text === pg.subtitle && o.text.length > 0 && o.font !== undefined; }), whole = function (o) { return !!o && o.visible && o.width > 0 && !o.truncated; };
        return { glass: Theme.mxBleed, name: whole(big), facts: whole(line), says: pg.subtitle, band: !!root.band() }; }
    FloatingWindow { implicitWidth: 1280; implicitHeight: 800; visible: true
        QtObject { id: wn; property string notice: ""; property var noticeRun: null; property bool active: true; property real x: 0; property real y: 0; function say(t) { } function holdNotice() { } function runNoticeUndo() { } }
        PhotosLib { id: pl }
        PhotosLibrary { id: pg; anchors.fill: parent; lib: pl; win: wn } }
    property var bar: null
    property var plan: [
        [600, function () { pl.reload(); }],                                                    // what the window does when it opens
        [function () { return pl.loaded && !pl.loading; }, function () { root.say("first", { first: pg.firstRun, words: root.words() }); var b = root.find(pg, function (o) { return o.text === "Look for one" && o.clicked !== undefined; }); if (b) b.clicked(); }, 15],
        [900, function () { root.say("looked", { words: root.words() }); }],
        [root.calm, function () { root.fill(400, 3); }, 5],
        [900, function () { root.tell("months"); root.say("head", root.head()); root.say("gone", { first: pg.firstRun }); root.bar = root.find(pg, function (o) { return o.slotX !== undefined; }); if (root.bar) root.bar.forceActiveFocus(Qt.TabFocusReason); }],
        [300, function () { root.tell("focus"); root.key(Qt.Key_Home); }],
        [200, function () { root.tell("home"); root.key(Qt.Key_Return); }],
        [700, function () { root.say("went", { cursor: pg.grid.cursor }); pg.setZoom("months"); }],
        [700, function () { pl.months = [3, 2, 1].map(function (m) { return { ym: "2026-0" + m, n: 5, videos: 0, last: 1767268800, places: [], cover: [] }; }); }],
        [500, function () { pg.grid.takeKeys(); root.key(Qt.Key_Right); root.say("cards", { rect: pg.grid.cardRect, card: pg.grid.card, n: pg.grid.cards.length }); root.key(Qt.Key_Return); root.say("opened", { zoom: pl.zoom }); pg.setZoom("days"); }],
        [root.calm, function () { root.fill(40, 1); }, 5],
        [700, function () { root.tell("days"); root.fill(900, 11); }],
        [700, function () { root.tell("years"); root.fill(5, 0); }],
        [700, function () { root.say("oneday", { lead: pg.grid.leadH }); pl.section = "places"; }],
        [900, function () { var m = root.find(pg, function (o) { return o.countryPicked !== undefined; }); root.say("empty", { waiting: pg.waiting, words: root.words() }); if (m) m.picked({ place: "Old Mill", country: "Exampleland" }); root.say("place", { q: pl.query_(), title: pl.title }); Qt.quit(); }]
    ]
"""
# the same view in the look without black glass
PLAIN = BODY[:BODY.index("    property var plan:")] + r"""
    property var plan: [
        [600, function () { pl.reload(); }],
        [function () { return pl.loaded && root.calm(); }, function () { root.fill(40, 1); }, 15],
        [700, function () { root.say("plain", root.head()); Qt.quit(); }]
    ]
"""
# the sheet of keys, in the room the usual window and the smallest one give it
KEYS = BODY[:BODY.index("    FloatingWindow {")] + r"""
    function look() { var f = root.find(hp, function (o) { return o.contentY !== undefined && o.boundsBehavior !== undefined; }), cut = [], n = 0;
        (function walk(o) { if (o.truncated === true) cut.push(o.text); if (o.modelData !== undefined && typeof o.modelData !== "string" && typeof o.modelData[1] === "string") n++; var k = o.children || []; for (var i = 0; i < k.length; i++) walk(k[i]); })(f.contentItem);
        return { below: Math.ceil(f.contentHeight - f.height - f.contentY), y: f.contentY, rows: n, cut: cut, all: hp.groups.reduce(function (a, g) { return a + g.rows.length; }, 0) }; }
    FloatingWindow { implicitWidth: 1280; implicitHeight: 800; visible: true
        Item { id: pg; width: 1240; height: 700
            ViewerHelp { id: hp; shown: true } } }
    property var plan: [
        [900, function () { root.say("usual", root.look()); pg.width = 684; pg.height = 390; }],
        [500, function () { root.say("small", root.look()); hp.forceActiveFocus(); for (var i = 0; i < 20; i++) root.key(Qt.Key_Down); root.say("down", root.look()); root.key(Qt.Key_Up); root.say("up", root.look()); Qt.quit(); }]
    ]
"""
STAND_IN = """import json, os, sys
with open(os.environ["T90_OUT"] + "/io.log", "a") as fh: fh.write(json.dumps(sys.argv[1:]) + "\\n")
if sys.argv[1] == "list":      # as photos-io.py streams it: a head, the rows, an end; a list without its end is not a whole one
    print(json.dumps({"head": True, "ok": True, "total": 0, "videos": 0, "thumbDir": ""}))
    print(json.dumps({"end": True}))
else:
    print(json.dumps({"ok": True, "items": [], "sections": {}, "albums": [], "sources": [], "count": 0}))
"""


def part_view(P):
    with A.room("t218p") as w:
        A.link(w, "python3")
        rows, log = A.qml(w, "photos", BODY)
        if not A.got_all(P, rows, ["first", "looked", "months", "head", "gone", "focus", "home", "went", "cards", "opened", "days", "years", "oneday", "empty", "place"], log, "the real library view"):
            return
        did = [json.loads(ln)[0] for ln in (w / "out/io.log").read_text().splitlines()]
        r = rows["first"]
        P.ok(r["first"] and all(x in r["words"] for x in ("From a folder", "Phone or camera", "Library folders", "No pictures yet", "Choose a folder", "Look for one")),
             "a library with nothing in it opens on its ways in", r)
        P.ok(not any("0 photos" in x for x in r["words"]), "and does not count to zero beside it", r["words"])
        P.ok(did.count("sources") == 1 and "No camera or phone connected" in rows["looked"]["words"], "a camera is looked for when its key is pressed, and only then", did)
        m = rows["months"]
        P.ok(m.get("band") and not rows["gone"]["first"] and m["lead"] > 0 and m["y"] == "l", "with pictures the reading is the first row of the grid", m)
        P.ok(m.get("by") == "month" and m["sum"] == m["items"] == 400 and m["top"] == 1 and m["inOrder"], "its bars are the months, oldest first, and add up to the list", m)
        P.ok(bool(rows["focus"]["says"]) and rows["home"]["says"] and rows["home"]["says"] != rows["focus"]["says"], "the keys name a bar: the newest first, Home the oldest", (rows["focus"], rows["home"]))
        P.ok(389 < rows["went"]["cursor"] < 400, "Enter on the oldest bar goes to its pictures", rows["went"])
        P.ok(rows["cards"]["n"] == 3 and rows["cards"]["card"] == 1 and rows["cards"]["rect"] and rows["opened"]["zoom"] == "days", "in Months the arrows walk the cards, the ring has a place, and Enter opens one", (rows["cards"], rows["opened"]))
        P.ok(rows["days"].get("by") == "day" and rows["days"]["n"] == 40 and rows["days"]["sum"] == 40, "a young library goes by the day", rows["days"])
        P.ok(rows["years"].get("by") == "year" and rows["years"]["sum"] == 900, "a long one goes by the year", rows["years"])
        P.ok(all(rows[k]["right"] is True for k in ("months", "days", "years")), "and every bar holds what a count of the list, picture by picture, gives it", [rows[k]["right"] for k in ("months", "days", "years")])
        P.ok(rows["oneday"]["lead"] == 0, "pictures of one single day bring no reading that only says it again", rows["oneday"])
        P.ok(rows["place"]["q"] == {"section": "places", "place": "Old Mill", "country": "Exampleland"}, "a pin asks for that place", rows["place"])
        h = rows["head"]
        P.ok(h["glass"] and h["name"] and h["facts"], "the head says its name and what is in it, whole", h)


def part_plain(P):
    with A.room("t218q") as w:
        A.link(w, "python3")
        (w / "h/.config/nyxus/settings.json").write_text('{"schema_version": 5, "theme_bleed": false}')
        rows, log = A.qml(w, "plain", PLAIN)
        if A.got_all(P, rows, ["plain"], log, "the real library view"):
            h = rows["plain"]
            P.ok(not h["glass"] and h["name"] and h["facts"] and not h["band"], "the head says the same there, and the band stays with the black glass", h)


def part_keys(P):
    with A.room("t218k") as w:
        rows, log = A.qml(w, "keys", KEYS)
        if A.got_all(P, rows, ["usual", "small", "down", "up"], log, "the real sheet of keys"):
            u, s, d = rows["usual"], rows["small"], rows["down"]
            P.ok(u["rows"] == u["all"] and u["below"] <= 0 and not u["cut"], "at the window's usual size every key is on it, none below its edge", u)
            P.ok(s["below"] > 0 and not s["cut"] and d["below"] <= 0 and rows["up"]["y"] < d["y"], "in a small window no word is cut, and the arrows reach the last key", (s, d, rows["up"]))


def part_filter(P):
    spec = importlib.util.spec_from_file_location("photos_io_t218", QS / "photos-io.py")
    io = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(io)
    w, par = io.section_where({"section": "places", "place": "Old Mill", "country": "Exampleland"})[:2]
    P.ok("place=?" in str(w) and "Old Mill" in par and "Exampleland" in par, "photos-io.py filters by the place it is given", (w, par))
    code = {n: re.sub(r"//[^\n]*", "", (QS / n).read_text(encoding="utf-8")) for n in ("PhotosLibrary.qml", "PhotosInfo.qml")}
    asks = [a for c in code.values() for a in re.findall(r'open\("place",\s*\{([^}]*)\}', c)]
    P.ok(len(asks) == 3 and all('section: "places"' in a for a in asks), "every way to a place names the section photos-io.py knows", asks)


def part_text(P):
    grid = re.sub(r"//[^\n]*", "", (QS / "PhotosGrid.qml").read_text(encoding="utf-8"))
    lib = re.sub(r"//[^\n]*", "", (QS / "PhotosLibrary.qml").read_text(encoding="utf-8"))
    P.ok(re.search(r"id: port\b[^{}]*clip: true", grid) is not None, "scrolled pictures are cut at the grid's own edge")
    band = lib[lib.index("component TimeBand"):lib.index("component WayIn")]
    first = lib[lib.index("component FirstView"):lib.index("function menuAt")]
    P.ok(not re.search(r"\b(Timer|Process|FileView)\s*\{", band + first), "neither the reading nor the first view keeps a clock or a program of its own")
    P.ok("lv." not in band and "lv." not in first, "both are told everything they need")
    P.ok(all(("function on%sChanged() { if (lv.lib.section === \"%s\") lv.answered = true; }" % (n.capitalize(), n)) in lib for n in ("trash", "folders", "places", "people")),
         "a section is called empty when its own list has come, not before")
    cards = re.sub(r"//[^\n]*", "", (QS / "PhotosCards.qml").read_text(encoding="utf-8"))
    pmap = re.sub(r"//[^\n]*", "", (QS / "PhotosMap.qml").read_text(encoding="utf-8"))
    P.ok(cards.count("SwaPlate { visible: !cd.framed }") == 2 and "RoseFace { bare: cd.framed" in cards and re.search(r"RoseFace \{\s*bare: edge\.on", pmap) is not None,
         "in High contrast a framed card and the map have one outline: the frame")
    P.ok(re.search(r"FocusRing \{ anchors\.fill: parent; active: strip\.activeFocus; radius: Theme\.rPlate \}", band) is not None,
         "the keyboard's ring goes round the card with its name's band, never through the name")


def main():
    work, bad = pathlib.Path(tempfile.mkdtemp(prefix="t218-photos-")), 0
    try:
        A.TREE["qs"] = A.real("qs")
        parts = [("the filter", part_filter), ("the text", part_text)]
        if A.TREE["qs"]:
            A.TREE["dir"] = work / "quickshell"
            shutil.copytree(QS, A.TREE["dir"], ignore=shutil.ignore_patterns("__pycache__", "*.bak*", ".git", "archive", "tests"))
            (A.TREE["dir"] / "photos-io.py").write_text(STAND_IN)
            parts[:0] = [("the view", part_view), ("the look without black glass", part_plain), ("the sheet of keys", part_keys)]
        else:
            print("FAIL qs is not installed, so the real QML could not be run")
            bad += 1
        for title, run in parts:
            P = A.Part("T-0218", title)
            try:
                run(P)
            except Exception:  # noqa: BLE001 - a part that breaks is a failure, the others still count
                P.ok(False, "the part ran to its end", traceback.format_exc()[-900:])
            print("\n%s: %s\n%s" % (P.name, P.title, "\n".join(P.rows)))
            bad += P.bad
    finally:
        shutil.rmtree(work, ignore_errors=True)
    print("\n%s" % ("PASS" if not bad else "%d FAILED" % bad))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
