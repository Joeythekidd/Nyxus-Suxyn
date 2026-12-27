#!/usr/bin/env python3
"""T-0259: the host of the desktop widgets (quickshell/Widgets.qml) with its three styles, and Classic's Photos card.

The real Widgets.qml and WidgetColumn.qml in a private, headless compositor (cage) and throwaway homes, with the plan runner of
test_audit_pack_data_safety.py. The helpers of the calendar, the forecast and Photos are stand-ins that do what the test writes down.

  login     the saved style is the first and only one that is built; an old or damaged name is Classic
  change    Open, Board, Classic: the same widgets in the same order with the same note; Photos off is off in all three; changed back
            before the other was ready, the column on show was never touched; Classic stands where it always stood
  readings  a calendar that answers, answers rubbish, ends badly or says nothing; a forecast that could not be asked for
  doors     the short Vitals opens System Monitor; Photos opens the picture on show, or the library when there is none
  card      Classic's Photos card: reading, a wide and a tall picture, no place, no library, failed; three sizes

Run: python3 -B tests/test_t0259_widgets_host.py [part ...]     (exit 0 = PASS)     T151_TREE=<checkout> tests another tree
"""
import json, os, pathlib, shutil, struct, sys, tempfile, zlib
sys.dont_write_bytecode = True
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import test_audit_pack_data_safety as A  # noqa: E402
import test_t0151_sticky as S  # noqa: E402

SEVEN = ["clock", "vitals", "sticky", "calendar", "weather", "nowplaying", "photos"]
# a helper of the tree, replaced: what it does is in ~/<name>.json, and every question is written down
FAKE = """import datetime, json, os, sys, time
h = os.path.expanduser("~/%(name)s.json")
with open(os.path.expanduser("~/asked"), "a") as f: f.write("%(name)s " + " ".join(sys.argv[1:]) + "\\n")
w = json.load(open(h)) if os.path.exists(h) else {"raw": "", "code": 1}
time.sleep(w.get("sleep", 0))
sys.stdout.write(w["raw"].replace("@today", datetime.date.today().isoformat())); sys.exit(w.get("code", 0))
"""
HOST = S.HOST + r"""
    property var trail: []
    Connections { target: root.host; function onWearsChanged() { root.trail = root.trail.concat([root.host.wears]); } }
    function look() {
        var c = host.column;
        return { wears: host.wears, trail: root.trail, all: host.shownSlugs, drawn: c ? c.shownNow() : null, pad: host.colPad, up: host.up, w: c ? c.width : 0,
                 y: host.colY0, barW: BarGeo.colW, barR: BarGeo.colRight, lines: host.items.length, photos: host.photoDay.on,
                 gutter: Theme.s8, col: Theme.wWidget };
    }
    function set(k, v) { SettingsStore.setValue(k, v); }
    function worn(s) { return function () { return !!root.host && root.host.wears === s && !!root.host.column; }; }
"""


def png(path, w, h):
    raw = b"".join(b"\0" + bytes(v for x in range(w) for v in (60, 40 + x % 200, 90)) for _ in range(h))
    def chunk(k, b): return struct.pack(">I", len(b)) + k + b + struct.pack(">I", zlib.crc32(k + b))
    pathlib.Path(path).write_bytes(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 2, 0, 0, 0)) + chunk(b"IDAT", zlib.compress(raw, 6)) + chunk(b"IEND", b""))


def home(w, **conf):
    S.home(w)
    (w / "h/.config/nyxus/settings.json").write_text(json.dumps(dict({"schema_version": 5, "widgets_auto_fade": False, "widget_nowplaying": True}, **conf)))
    does(w, "calendar", raw=json.dumps({"events": []}))
    does(w, "photos", raw=json.dumps({"ok": True, "day": "@today", "state": "empty"}))
    A.link(w, "setpriv")
    A.stub(w, "nyxus-viewer")
    return w / "h"


def does(w, name, **what):
    (w / "h" / (name + ".json")).write_text(json.dumps(what))


def clean(P, log):
    bad = [x for x in log.split("\n") if ("Widget" in x or "BarGeo" in x) and any(e in x for e in ("TypeError", "ReferenceError", "Binding loop", "Unable to assign", "is not a type", "did not load"))]
    P.ok(not bad, "no error in the log", bad[:4])


def login(P):
    body = HOST + r"""
    property var plan: [
        [function () { return !!root.host && root.host.wears !== ""; }, function () { }, 12],
        [300, function () { root.say("end", root.look()); Qt.quit(); }]
    ]
"""
    for conf, want in (({}, "classic"), ({"widget_style": "open"}, "open"), ({"widget_style": "board", "widget_style_clock": "deck"}, "board"), ({"widget_style": "orrery"}, "classic"), ({"widget_style": 7}, "classic")):
        with A.room("t259l") as w:
            home(w, **conf)
            rows, log = S.qml(w, "login", body)
            if not A.got_all(P, rows, ["end"], log, "saved: %s" % conf):
                continue
            r = rows["end"]
            P.ok(r["wears"] == want and r["trail"] in ([want], []) and sorted(r["drawn"]) == sorted(r["all"]), "   it is %s from the first, and nothing else was built before it" % want, r)
            clean(P, log)


def change(P):
    body = HOST + r"""
    property var was: null
    property var plan: [
        [root.worn("classic"), function () { root.host.addLine("Eggs"); root.host.noteSaveNow(); root.host.saveOrder(["weather", "clock", "vitals", "sticky", "calendar", "nowplaying", "photos"]); }, 8],
        [700, function () { root.say("classic", root.look()); root.set("widget_style", "open"); }],
        [root.worn("open"), function () { }, 3],
        [500, function () { root.say("open", root.look()); root.set("widget_photos", false); }],
        [600, function () { root.say("open-off", root.look()); root.set("widget_style", "board"); }],
        [root.worn("board"), function () { }, 3],
        [500, function () { root.say("board-off", root.look()); root.set("widget_photos", true); }],
        [600, function () { root.say("board", root.look()); root.was = root.host.column; root.set("widget_style", "open"); root.set("widget_style", "board"); }],
        [1500, function () { var o = root.look(); o.same = root.host.column === root.was; root.say("flip", o); root.set("widget_photos", false); root.set("widget_style", "classic"); }],
        [root.worn("classic"), function () { }, 3],
        [500, function () { root.say("classic-off", root.look()); root.set("widget_photos", true); }],
        [600, function () { root.say("back", root.look()); root.set("widget_style", "monolith"); }],
        [600, function () { root.say("old", root.look()); Qt.quit(); }]
    ]
"""
    with A.room("t259c") as w:
        home(w)
        rows, log = S.qml(w, "change", body, secs=70)
        steps = ["classic", "open", "open-off", "board-off", "board", "flip", "classic-off", "back", "old"]
        if not A.got_all(P, rows, steps, log, "through the styles"):
            return
        full = [s for s in ("weather", "clock", "vitals", "sticky", "calendar", "nowplaying", "photos") if s in rows["classic"]["all"]]      # Now Playing hides without a player
        P.ok("photos" in full and rows["classic"]["all"] == full, "Classic has the seventh widget, in the saved order", rows["classic"])
        for k in steps:
            want = [s for s in full if s != "photos"] if k.endswith("off") else full
            r = rows[k]
            P.ok(r["wears"] == {"flip": "board", "back": "classic", "old": "classic"}.get(k, k.split("-")[0]) and r["all"] == want and r["drawn"] == want, "%s: the same widgets in the same order" % k, r)
            P.ok(r["lines"] == rows["classic"]["lines"] and r["photos"] == (("photos" in want) and r["up"]), "   the same note, and Photos asks only while it is on", r)
        # (cage has no layer surfaces, so the window itself is never laid out here: these are the sizes it asks for)
        for k in ("classic", "classic-off", "back", "old"):
            r = rows[k]
            P.ok(r["pad"] == 0 and r["w"] == r["col"] and r["barR"] == r["y"] == r["gutter"], "%s: Classic is as wide, and as far from the edges, as it always was" % k, r)
        for k in ("open", "board"):
            r = rows[k]
            P.ok(r["pad"] > 0 and r["y"] == 0 and r["w"] == r["pad"] + r["col"] + r["gutter"] and r["barW"] == r["col"] and r["barR"] == r["gutter"],
                 "%s: its pieces stand on Classic's place, its line beside them, and the bar's fog knows it" % k, r)
        P.ok(rows["flip"]["same"] is True and rows["flip"]["trail"] == rows["board"]["trail"], "changed and changed back at once: the column on show was never touched", rows["flip"])
        P.ok(rows["old"]["trail"][-4:] == ["classic", "open", "board", "classic"] or rows["old"]["trail"] == ["open", "board", "classic"], "every style was built once", rows["old"]["trail"])
        conf = json.loads((w / "h/.config/nyxus/settings.json").read_text())
        P.ok(conf.get("widget_style") == "monolith", "a name nobody knows is left as it was saved", conf)
        clean(P, log)


def readings(P):
    body = HOST + r"""
    function cal() { var a = host.calAgenda; return { read: host.calRead, failed: host.calFailed, at: host.calReadAt, n: host.calEvents.length }; }
    Process { id: put }
    function does(name, o) { put.running = false; put.command = ["sh", "-c", "printf '%s' \"$1\" > \"$HOME/$2.json\"", "x", JSON.stringify(o), name]; put.running = true; }
    readonly property string two: JSON.stringify({ events: [{ iso: "2030-01-01", title: "A" }, { iso: "2030-01-02", title: "B" }] })
    property var plan: [
        [function () { return !!root.host; }, function () { root.host.calPatience = 900; }, 8],
        [900, function () { root.does("calendar", { raw: root.two }); }],
        [400, function () { root.host.calRefresh(); }],
        [900, function () { root.say("read", root.cal()); root.does("calendar", { raw: "Traceback" }); }],
        [400, function () { root.host.calRefresh(); }],
        [900, function () { root.say("rubbish", root.cal()); root.does("calendar", { raw: root.two }); }],
        [400, function () { root.host.calRefresh(); }],
        [900, function () { root.say("again", root.cal()); root.does("calendar", { raw: "", sleep: 60 }); }],
        [400, function () { root.host.calRefresh(); }],
        [2400, function () { root.say("silent", root.cal()); root.does("calendar", { raw: root.two, sleep: 0.5 }); }],
        [400, function () { root.host.calRefresh(); root.host.calRefresh(); root.host.calRefresh(); }],
        [250, function () { var o = root.cal(); root.say("asking", o); }],
        [1900, function () { root.say("thrice", root.cal()); Qt.quit(); }]
    ]
"""
    with A.room("t259r") as w:
        home(w)
        does(w, "calendar", raw="", code=1)
        rows, log = S.qml(w, "readings", body)
        if A.got_all(P, rows, ["read", "rubbish", "again", "silent", "asking", "thrice"], log, "the calendar"):
            f = lambda k: (rows[k]["read"], rows[k]["failed"], rows[k]["n"])
            P.ok(f("read") == (True, False, 2) and rows["read"]["at"] > 0, "it answers: read, with the time", rows["read"])
            P.ok(f("rubbish") == (True, True, 2) and rows["rubbish"]["at"] == rows["read"]["at"], "it answers rubbish: failed; what was read stays, with its own time", rows["rubbish"])
            P.ok(f("again") == (True, False, 2) and rows["again"]["at"] > rows["read"]["at"], "it answers again: that is over", rows["again"])
            P.ok(f("silent") == (True, True, 2), "it says nothing: stopped, and that is a failure", rows["silent"])
            P.ok(f("thrice") == (True, False, 2) and rows["thrice"]["at"] > rows["again"]["at"], "asked three times at once: one answer, no failure from the two that were cut short", rows["thrice"])
        clean(P, log)
    old = os.environ.get("NYXUS_FORECAST_NOFETCH")
    body = HOST + r"""
    property var plan: [
        [function () { return !!root.host; }, function () { }, 8],
        [700, function () { root.say("start", { failed: root.host.noFetch ? "no question is put here" : root.host.wxFailed }); Qt.quit(); }]
    ]
"""
    with A.room("t259w") as w:                      # the sealed run never fetches; what is held here is that no question is no failure
        home(w)
        rows, log = S.qml(w, "wx", body)
        if A.got_all(P, rows, ["start"], log, "the forecast"):
            P.ok(rows["start"]["failed"] in (False, "no question is put here"), "nothing was asked, so nothing failed", rows["start"])
    src = (S.QS / "Widgets.qml").read_text(encoding="utf-8")
    P.ok("root.wxFailed = code !== 0" in src and old == os.environ.get("NYXUS_FORECAST_NOFETCH"), "a forecast helper that ends badly is a failure (source)")


def doors(P):
    body = HOST + r"""
    property var plan: [
        [function () { return !!root.host; }, function () { root.host.photosGo = true; root.host.openApp("monitor"); }, 8],
        [function () { return root.host.photoDay.face !== "reading"; }, function () { root.say("one", { monitor: Bus.sysmonOpen, face: root.host.photoDay.face, file: root.host.photoDay.file }); Bus.sysmonOpen = false;
                                                                                    root.host.openApp("photos"); }, 2],
        [900, function () { root.say("two", { viewer: Bus.viewerOpen, copy: root.host.copyFor("photos") }); Qt.quit(); }]
    ]
"""
    for name, pic in (("no library", None), ("a picture", "/tmp/a b.heic")):
        with A.room("t259d") as w:
            home(w)
            if pic:
                png(w / "h/made.png", 40, 30)               # a real one: a picture that cannot be drawn is asked about again, and then a failure
                does(w, "photos", raw=json.dumps({"ok": True, "day": "@today", "state": "picture", "path": str(w / "h/made.png"), "file": pic, "title": "a b", "date": "", "place": "", "w": 4, "h": 3}))
            rows, log = S.qml(w, "doors", body)
            if not A.got_all(P, rows, ["one", "two"], log, name):
                continue
            seen = A.soon(w, "nyxus-viewer") if pic else A.calls(w, "nyxus-viewer")
            seen = A.calls(w, "nyxus-viewer")
            P.ok(rows["one"]["monitor"] is True, "   the short Vitals opens System Monitor", rows["one"])
            if pic:
                P.ok(seen and "a\\ b.heic" in seen[0] and rows["two"]["viewer"] is False, "   Photos opens the picture itself, not the copy made for the widget", (seen, rows))
            else:
                P.ok(rows["one"]["face"] == "empty" and rows["two"]["viewer"] is True and not seen, "   Photos opens the library", (rows, seen))
            P.ok(not rows["two"]["copy"], "   its menu offers nothing to copy", rows["two"])
            clean(P, log)


def card(P):
    body = r"""
    QtObject {
        id: day
        property string face: "reading"; property string path: ""; property string file: ""; property string title: ""; property string place: ""; property string date: ""; property real ratio: 0
        property var gone: []
        function broken(p) { day.gone = day.gone.concat([p]); }
    }
    QtObject { id: fake; property int szPhotos: 1; property var photoDay: day; property var opened: []; function openApp(s) { fake.opened = fake.opened.concat([s]); } }
    FloatingWindow { id: win; visible: true; implicitWidth: 600; implicitHeight: 700; color: "#000000"
        WidgetColumn { id: wc; host: fake; slugs: ["photos"]; height: 700 } }
    function kids(it, acc) { var k = it.children || []; for (var i = 0; i < k.length; i++) { if (k[i].visible) { acc.push(k[i]); root.kids(k[i], acc); } } return acc; }
    function shown() {
        var c = wc.cardFor("photos"), out = { h: Math.round(c.height), w: c.width, words: [], pic: null, frame: "" };
        root.kids(c, []).forEach(function (t) {
            var p = t.mapToItem(c, 0, 0);
            if (t.contentWidth !== undefined && String(t.text) !== "" && t.width > 0) out.words.push({ t: String(t.text), x: Math.round(p.x), y: Math.round(p.y), w: Math.round(t.contentWidth), h: Math.round(t.height), lines: t.lineCount, tap: t.tapped !== undefined });
            if (t.path !== undefined && t.ratio !== undefined && t.ready !== undefined) out.pic = { x: Math.round(p.x), y: Math.round(p.y), w: Math.round(t.width), h: Math.round(t.height), ready: t.ready };
        });
        return out;
    }
    function put(o) { ["place", "date", "path", "file"].forEach(function (k) { day[k] = o[k] || ""; }); day.ratio = o.ratio || 0; day.face = o.face; fake.szPhotos = o.sz === undefined ? 1 : o.sz; }
    readonly property string dir: Quickshell.env("HOME") + "/"
    property var jobs: [%s]
    property var plan: {
        var l = [[600, function () { root.put(root.jobs[0][1]); }]];
        root.jobs.forEach(function (j, i) { l.push([700, function () { root.say(j[0], root.shown()); if (i + 1 < root.jobs.length) root.put(root.jobs[i + 1][1]); }]); });
        l.push([900, function () { root.say("end", { gone: day.gone }); Qt.quit(); }]);
        return l;
    }
"""
    wide = {"face": "read", "path": "wide.png", "ratio": 1.5, "date": "14 November 2025", "place": "Mirror Lake"}
    tall = {"face": "read", "path": "tall.png", "ratio": 0.66, "date": "3 May 2024", "place": "The harbour of Saint-Pierre-et-Miquelon in the evening"}
    jobs = [("reading", {"face": "reading"}), ("wide", wide), ("wide-s", dict(wide, sz=0)), ("wide-l", dict(wide, sz=2)), ("tall", tall), ("tall-s", dict(tall, sz=0)), ("tall-l", dict(tall, sz=2)),
            ("noplace", dict(wide, place="", date="")), ("tall-noplace", dict(tall, place="")), ("empty", {"face": "empty"}), ("empty-s", {"face": "empty", "sz": 0}), ("failed", {"face": "failed"}),
            ("gone", dict(wide, path="not here.png"))]
    with A.room("t259p") as w:
        h = home(w)
        png(h / "wide.png", 300, 200)
        png(h / "tall.png", 200, 300)
        for _, j in jobs:
            if j.get("path"):
                j["path"] = str(h / j["path"]) if not j["path"].startswith("/") else j["path"]
        rows, log = S.qml(w, "card", body % ", ".join(json.dumps([k, j]) for k, j in jobs))
        if not A.got_all(P, rows, [k for k, _ in jobs] + ["end"], log, "Classic's Photos card"):
            return
        for k, j in jobs:
            r = rows[k]
            words = [x["t"] for x in r["words"]]
            out = [x for x in r["words"] if x["x"] < 8 or x["x"] + x["w"] > r["w"] - 8 or x["y"] < 0 or x["y"] + x["h"] > r["h"] - 6]
            P.ok(not out, "%s: every word is inside the card" % k, out)
            both = [(a["t"], b["t"]) for i, a in enumerate(r["words"]) for b in r["words"][i + 1:] if min(a["x"] + a["w"], b["x"] + b["w"]) - max(a["x"], b["x"]) > 1 and min(a["y"] + a["h"], b["y"] + b["h"]) - max(a["y"], b["y"]) > 3]
            P.ok(not both, "   and none lies on another", both)
            if j["face"] == "read":
                p = r["pic"]
                P.ok(p is not None and p["x"] >= 12 and p["x"] + p["w"] <= r["w"] - 12 and p["y"] + p["h"] <= r["h"] - 8 and p["ready"] == (k != "gone"), "   its picture is inside it", r)
                P.ok(all(x in words for x in (j["place"], j["date"]) if x), "   with the place and the date it was given", words)
                if j["ratio"] < 1 and j["place"]:
                    q = [x for x in r["words"] if x["t"] == j["place"]][0]
                    P.ok(q["x"] >= p["x"] + p["w"] + 6 and p["w"] < p["h"], "   a tall one keeps its shape, its place beside it", (p, q))
            else:
                say = {"reading": "Choosing the picture of the day", "empty": "A picture a day, from your own", "failed": "The pictures could not be read"}[j["face"]]
                P.ok(r["pic"] is None and say in words, "   it says: " + say, r)
                P.ok((j["face"] == "reading") == (not any(x["tap"] and x["t"] in ("Add pictures in Photos", "Open Photos to see why") for x in r["words"])), "   and what to do, when there is something to do", words)
        P.ok(rows["wide-s"]["h"] < rows["wide"]["h"] < rows["wide-l"]["h"], "Small, Medium and Large are three heights", [rows[k]["h"] for k in ("wide-s", "wide", "wide-l")])
        P.ok(rows["end"]["gone"] == [str(h / "not here.png")], "a file that can not be drawn is told to the host, once", rows["end"])
        clean(P, log)


PARTS = {"login": login, "change": change, "readings": readings, "doors": doors, "card": card}


def main():
    A.TREE["qs"] = A.real("qs")
    if not A.TREE["qs"] or not A.real("cage") or os.getuid() == 0:
        print("FAIL qs or cage is not installed, or this is root, so it could not be tried")
        return 1
    want, work, bad = [a for a in sys.argv[1:] if a in PARTS] or list(PARTS), pathlib.Path(tempfile.mkdtemp(prefix="t259-tree-")), 0
    try:
        A.TREE["dir"] = work / "quickshell"
        shutil.copytree(S.QS, A.TREE["dir"], ignore=shutil.ignore_patterns("__pycache__", "*.bak*", ".git", "archive", "tests"))
        for name in ("calendar", "photos"):
            (A.TREE["dir"] / (name + "-io.py")).write_text(FAKE % {"name": name})
        import concurrent.futures, traceback

        def one(name):
            P = A.Part("T-0259", name)
            try:
                PARTS[name](P)
            except Exception:  # noqa: BLE001 - a part that breaks is a failure, the others still count
                P.ok(False, "the part ran to its end", traceback.format_exc()[-900:])
            return P
        with concurrent.futures.ThreadPoolExecutor(2) as ex:
            for P in ex.map(one, want):
                print("\n%s\n%s" % (P.title, "\n".join(P.rows)), flush=True)
                bad += P.bad
    finally:
        shutil.rmtree(work, ignore_errors=True)
    print("\ntest_t0259_widgets_host: %s" % ("PASS" if not bad else "FAIL (%d)" % bad))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
