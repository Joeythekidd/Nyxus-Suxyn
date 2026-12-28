#!/usr/bin/env python3
"""T-0276: Annotate, Help and Reader at the smallest size of their window, at the usual one and at a large one.

The REAL windows in a sealed room (t0265_room.py), measured where the words stand:
1. Annotate: every tool of the panel beside the picture is there with its letter, whole, inside the panel's line and over
   the foot bar; no button of the two bars lies over another; undo and redo are always there.
2. Help's first page: every word stands inside the line of its card, every part has its count, the tiles are not shortened.
3. Reader's shelf: with few books no title is shortened and the books share the whole board.
4. Calendar's warning is read whole, at the smallest size too.
Run: python3 -B tests/test_t0276_sizes.py [annotate|help|reader|calendar]     T276_QS=<quickshell folder> tests another tree
     T276_SHOTS=dir keeps a picture of every size
"""
import os, pathlib, struct, sys, zlib

HERE = pathlib.Path(__file__).resolve().parent
QS = pathlib.Path(os.environ.get("T276_QS", HERE.parent)).resolve()
sys.path.insert(0, str(HERE))
import t0265_room as R  # noqa: E402

want = set(sys.argv[1:]) or {"annotate", "help", "reader", "calendar"}
SHOTS = os.environ.get("T276_SHOTS", "")
bad = 0

R.PROBE = R.PROBE.replace("    function named(n)", r"""    function rect(it) { var p = it.mapToItem(win.contentItem, 0, 0); return { x: p.x, y: p.y, r: p.x + it.width, b: p.y + it.height }; }
    function words() { var o = []; root.walk(function (it) { if (typeof it.text === "string" && it.text.trim() !== "" && it.contentWidth !== undefined && it.truncated !== undefined) o.push(it); }); return o; }
    // A text with a short form ("long\u009Cshort") counts as truncated for Qt once the short one is shown: it is cut only if that does not fit either.
    TextMetrics { id: tm }
    function isCut(t) {
        if (!t.truncated) return false;
        var v = t.text.split("\u009C");
        if (v.length < 2) return true;
        tm.font = t.font; tm.text = v[v.length - 1];
        return tm.advanceWidth > t.width + 0.5;
    }
    function shortened() { return root.words().filter(root.isCut).map(function (t) { return t.text.replace(/\u009C.*/, ""); }); }
    // words that stand outside the line of the card they belong to. (What a list has scrolled away under its own edge is not on show.)
    function overLine() {
        var o = [];
        root.words().forEach(function (t) {
            var a = root.rect(t);
            for (var p = t.parent; p; p = p.parent) {
                if (p.clip === true) { var c = root.rect(p); if (a.y >= c.b || a.b <= c.y) return; }
                if (p.inset !== undefined && p.lead !== undefined && p.capH !== undefined) {
                    var f = root.rect(p), w = Math.min(t.width, t.contentWidth);
                    if (a.x < f.x - 1 || a.x + w > f.r + 1 || a.y < f.y - 1 || a.b > f.b + 1) o.push(t.text.slice(0, 40) + " (" + p.title + ")");
                    return;
                }
            }
        });
        return o;
    }
    function buttons() { var o = []; root.walk(function (it) { if (it.glyph !== undefined && it.tip !== undefined && it.off !== undefined && it.tip !== "") o.push(it); }); return o; }
    function onTop() {
        var o = [], b = root.buttons().map(function (x) { return { n: x.tip, r: root.rect(x) }; });
        for (var i = 0; i < b.length; i++) for (var k = i + 1; k < b.length; k++) {
            var p = b[i].r, q = b[k].r;
            if (Math.min(p.r, q.r) - Math.max(p.x, q.x) > 1 && Math.min(p.b, q.b) - Math.max(p.y, q.y) > 1) o.push(b[i].n + " | " + b[k].n);
        }
        return o;
    }
    function named(n)""", 1)


def ok(good, what, more=""):
    global bad
    bad += not good
    print("%-5s %s%s" % ("ok" if good else "FAIL", what, "" if good or more == "" else "   " + str(more)[:600]), flush=True)


def walk(room, name, sizes, get, first, js="", secs=100):
    steps = [{"n": "open", "size": sizes[-1], "hold": 1200, "until": first, "most": 15000, "quiet": True}]
    for s in sizes:
        steps.append({"n": s, "size": s, "js": js, "hold": 1300, "get": get, **({"shot": "%s/%s-%s.png" % (SHOTS, name, s)} if SHOTS else {})})
    said = room.run(steps, secs=secs)
    ok(room.done() and not room.errors(), name + ": every size is walked, no complaint from the engine", room.errors()[:4] or room.log[-600:])
    for s in sizes:
        got = said.get(s) or {}
        w, h = (int(x) for x in s.split("x"))
        if not got or abs(got["size"][0] - w) > 12:
            if R.REAL["wlr-randr"]:
                ok(False, "%s %s: the window took the size" % (name, s), got.get("size"))
            else:
                print("--    %s %s: left out, wlr-randr is not installed" % (name, s))
            continue
        yield s, got["got"] or {}, got["texts"]


def png(p, w, h):
    def part(t, d):
        return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d))
    p.write_bytes(b"\x89PNG\r\n\x1a\n" + part(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)) + part(b"IDAT", zlib.compress((b"\0" + bytes((80, 60, 110)) * w) * h)) + part(b"IEND", b""))


if "annotate" in want:
    print("== Annotate")
    room = R.Room(QS, app="VShot", opened="Bus.screenshotOpen = true")
    try:
        (room.tree / "VShot.qml").write_text("""import QtQuick
import Quickshell
Scope {
    property alias app: shot
    readonly property var ed: shot.editorWindow
    readonly property var contentItem: ed && ed.visible ? ed.contentItem : shot.hubWindow.contentItem
    property bool visible: true
    Screenshot { id: shot }
}
""")
        with open(room.tree / "qmldir", "a") as f:
            f.write("\nVShot 1.0 VShot.qml\n")
        d = room.home / "Pictures/Screenshots"
        d.mkdir(parents=True)
        png(d / "one.png", 1920, 1200)
        TOOLS = ["Select", "Pen", "Highlighter", "Line", "Arrow", "Rectangle", "Ellipse", "Step", "Text", "Blur", "Pixelate", "Crop", "Copy text"]
        look = "({ over: overLine(), cut: shortened(), top: onTop(), undo: buttons().filter(function (b) { return /^(Undo|Redo) /.test(b.tip); }).length, side: win.ed.width >= 980, n: buttons().length })"
        n = set()
        # 986x633: the smallest window that has the panel
        for s, g, t in walk(room, "annotate", ("900x600", "986x633", "1040x700", "1080x720", "1280x800", "1920x1200"), look, "win.app.hubWindow.libDir !== ''", "win.app.annotate('%s')" % (d / "one.png")):
            ok(g.get("over") == [], "%s: no tool stands outside the panel's line" % s, g.get("over"))
            ok(g.get("cut") == [], "%s: no word is shortened" % s, g.get("cut"))
            ok(g.get("top") == [], "%s: no button lies over another" % s, g.get("top"))
            ok(g.get("undo") == 2, "%s: undo and redo are there, once" % s, g.get("undo"))
            n.add(g.get("n"))
            if g.get("side"):
                ok(all(x in t for x in TOOLS) and all(t.count(x) >= 1 for x in "VPHLAROSNTBXCE" if x != "S"), "%s: all thirteen tools are there with their letters" % s, t)
    finally:
        room.close()

if "help" in want:
    print("== Help")
    room = R.Room(QS, app="Help", opened="Bus.helpOpen = true")
    try:
        look = "({ over: overLine(), cut: shortened(), out: outside(), parts: win.catCards.map(function (c) { return [c.name, String(c.count)]; }) })"
        for s, g, t in walk(room, "help", ("720x480", "800x600", "1020x720", "1920x1200"), look, "win.topics.length > 0", "win.go('@home')"):
            ok(g.get("over") == [] and g.get("out") == [], "%s: every word stands inside its card" % s, [g.get("over"), g.get("out")])
            nav = [x for x in g.get("cut", ["?"]) if x in ("How can we help?", "Keyboard shortcuts", "Start here", "What's new", "Something is wrong", "Take the tour", "Run the welcome again")
                   or "pages" in x or "read" in x or "bookmark" in x or x.endswith(".") or x in [p[0] for p in g.get("parts", [])]]
            ok(nav == [], "%s: no word of the page is shortened" % s, nav)
            ok(len(g.get("parts", [])) >= 5 and all(p[0] in t and p[1] in t for p in g["parts"]), "%s: every part of the book has its name and its count" % s, g.get("parts"))
    finally:
        room.close()

if "reader" in want:
    print("== Reader")
    LONG = "The long walk home through the hills in winter"
    for names in (("The long walk home", "Knots", "A year of bread", "Tiny"), (LONG,), tuple("Book number %d of the shelf" % i for i in range(14))):
        room = R.Room(QS, app="Reader", opened="Bus.readerOpen = true")
        try:
            d = room.home / "Books"
            d.mkdir()
            for n in names:
                (d / (n + ".txt")).write_text("Title: %s\n\n%s\n" % (n, "word " * 400))
            room.helper("reader-io.py", "addfolder", d)
            look = """(function () {
                var sp = [], cut = [];
                root.walk(function (it) { if (it.objectName === "spine") { sp.push(root.rect(it)); root.walk(function (t) { if (t.truncated === true) cut.push(t.text); }, it); } });
                var b = null; root.walk(function (it) { if (it.spineW !== undefined && it.fits !== undefined) b = root.rect(it); });
                return { n: sp.length, cut: cut, left: b && sp.length ? sp[0].x - b.x : 0, right: b && sp.length ? b.r - sp[sp.length - 1].r : 0, w: b ? b.r - b.x : 0,
                         on: sp.some(function (a, i) { return i > 0 && a.x < sp[i - 1].r; }) };
            })()"""
            for s, g, t in walk(room, "reader-%d" % len(names), ("820x520", "1160x760", "1920x1200"), look, "win.books.length === %d" % len(names)):
                if not g.get("n"):
                    ok(s == "820x520" or len(names) > 4, "%s, %d books: the shelf is up" % (s, len(names)), g)
                    continue
                ok(g["n"] == len(names) and not g["on"], "%s, %d books: each has its spine, none over another" % (s, len(names)), g)
                if len(names) <= 4:
                    ok(g["cut"] == [], "%s, %d books: no title is shortened" % (s, len(names)), g["cut"])
                    ok(abs(g["left"] - g["right"]) <= 3, "%s, %d books: they share the whole board, none of its sides is left empty" % (s, len(names)), g)
        finally:
            room.close()

if "calendar" in want:
    print("== Calendar's warning")
    room = R.Room(QS, opened="win.patience = 1500; Bus.calendarOpen = true")
    try:
        (room.st / "mode").write_text("dead")
        # "not read" over today's strip, at every quarter of an hour: the needle never stands in it, and it never leaves the strip
        needle = """(function () {
            var st = null, t = null, bad = [];
            root.walk(function (it) { if (it.spans !== undefined && it.blockH !== undefined && it.at !== undefined) st = it; });
            if (!st) return [];
            root.walk(function (it) { if (it.text === "not read") t = it; }, st);
            if (!t || !st.today) return ["no words, or not today"];
            for (var q = 0; q <= 96; q++) { st.at = q / 96; var n = (st.width - 1) * st.at; if (t.x < 0 || t.x + t.width > st.width + 0.5 || n > t.x - 2 && n < t.x + t.width + 2) bad.push(q / 4); }
            return bad;
        })()"""
        look = "({ hit: " + needle + ", cut: shortened().filter(function (t) { return /could not be read|^[A-Z][a-z]+  20/.test(t); }), up: root.has('so these days are not empty  ·  The calendar helper did not answer') })"
        for s, g, t in walk(room, "calendar-warning", ("860x520", "1020x640", "1280x800", "1920x1200"), look, "win.readFault !== ''"):
            ok(g.get("cut") == [] and g.get("up") is True, "%s: the warning and the name of the small month are read whole" % s, g)
            ok(g.get("hit") == [], "%s: the line of the present minute never runs through 'not read'" % s, g.get("hit"))
    finally:
        room.close()

print("test_t0276_sizes: " + ("%d FAILED" % bad if bad else "all passed"))
sys.exit(1 if bad else 0)
