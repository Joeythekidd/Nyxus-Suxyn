#!/usr/bin/env python3
"""T-0145, measured off screen: the real Store, Clock and System Monitor windows are built from the tree in a
throwaway home (Qt's offscreen platform: no display, no bus, no network, no live compositor) and their items are MEASURED.
(Built from the Store, the Clock and the System Monitor; Screenshot is not measured here.)

  store   at every size the Store allows (and one under it), in English: the banner's Install and Details buttons are
          whole, nothing of the shelf of marks lies on them, and each answers a real click
  clock   1, 5, 7, 12 and 30 cities, thirty in ONE zone, and each of them compared from -12 h to +12 h: no name in the sky lies
          on another name, on a point, on the two hours under the horizon, or outside the sky (so never on the page's
          buttons or its rows); a crowded spot shows at most three names and "+N"; every city is in the list
  sysmon  the Busiest cells are still the same items after five samples that reorder the programs, the keyboard is still on
          the cell it was put on, that cell still stands for the same program, and Enter opens THAT program; a program
          that ended says so and takes no key; with the keyboard elsewhere the order is live; no program without a
          reading is listed

Run: python3 -I -B tests/test_t0145_live.py [store|clock|sysmon] [--tree DIR]     (exit 0 = PASS)
"""
import importlib.util, json, pathlib, shutil, sys, tempfile, traceback

HERE = pathlib.Path(__file__).resolve().parent
ARGS = sys.argv[1:]
QS = pathlib.Path(ARGS[ARGS.index("--tree") + 1]).resolve() if "--tree" in ARGS else HERE.parent / "quickshell"
ONLY = [a for i, a in enumerate(ARGS) if not a.startswith("--") and (i == 0 or ARGS[i - 1] != "--tree")]
_spec = importlib.util.spec_from_file_location("t90_bench", HERE / "test_audit_pack_data_safety.py")
B = importlib.util.module_from_spec(_spec)      # the bench: a sealed PATH, a home, one run of the real tree
_spec.loader.exec_module(B)

LOOK = '{"schema_version":5,"look_set":"ice","sky_glass":true,"glass_rich":true,"accent_tone":"orchid","theme_black_glass":true,"theme_wear":3}'

# what every part measures with
COMMON = r"""
    function acc(i) { try { return String(i.Accessible.name || ""); } catch (e) { return ""; } }
    function shown(i) { for (var p = i; p; p = p.parent) if (!p.visible || p.opacity === 0) return false; return true; }
    function walk(i, f) { if (!i) return; f(i); var c = i.children || []; for (var k = 0; k < c.length; k++) root.walk(c[k], f); }
    function all(top, test) { var o = []; root.walk(top, function (i) { try { if (test(i)) o.push(i); } catch (e) {} }); return o; }
    function rect(i) { var p = i.mapToItem(null, 0, 0); return { x: Math.round(p.x), y: Math.round(p.y), w: Math.round(i.width), h: Math.round(i.height) }; }
    function hit(a, b) { return a.x < b.x + b.w && b.x < a.x + a.w && a.y < b.y + b.h && b.y < a.y + a.h; }
    function inside(a, b) { return a.x >= b.x && a.y >= b.y && a.x + a.w <= b.x + b.w && a.y + a.h <= b.y + b.h; }
    function isText(i) { return i.text !== undefined && i.font !== undefined && i.elide !== undefined; }
    // a text that is cut: it would be wider than the place it has
    function cut(i) { return i.truncated === true || Math.round(i.implicitWidth) > Math.round(i.width) + 1; }
    TestEvent { id: ev }
    // a real click on a button: where = 0 near its left end, 1 its middle, 2 near its right end
    function click(win, r, where) { return ev.mouseClick(win.contentItem, where === 0 ? r.x + 6 : where === 2 ? r.x + r.w - 6 : r.x + r.w / 2, r.y + r.h / 2, Qt.LeftButton, Qt.NoModifier, -1); }
    // a FloatingWindow takes a new size only while it is hidden
    function resize(win, flag, w, h) { Bus[flag] = false; win.minimumSize = Qt.size(200, 200); win.implicitWidth = w; win.implicitHeight = h; Bus[flag] = true; }
"""

# ══ STORE ════════════════════════════════════════════════════════════════════════════════════════════════════════
SIZES = [(1180, 760), (1060, 700), (1000, 640), (940, 600), (860, 560)]
STORE = COMMON + r"""
    Store { id: app }
    property var sizes: %s
    function home() { return root.all(app.contentItem, function (i) { return i.heroAt !== undefined && i.hero !== undefined; })[0] || null; }
    function banner() {
        var h = root.home(); if (!h) return null;
        var f = app.featured.map(function (a) { return String(a.name); });
        var det = root.all(h, function (i) { return i.clicked !== undefined && i.ghost === true && i.icon === "info" && root.shown(i); });
        var act = root.all(h, function (i) { return i.store !== undefined && i.app !== undefined && i.compact === false && root.shown(i); });
        // the shelf: whatever stands for a featured app in the banner's row of marks or dots (any item a pointer can land on)
        var row = root.all(h, function (i) { return i.spacing !== undefined && i.children.length >= f.length && f.length > 0 && i.anchors.right !== undefined
                                                    && root.all(i, function (c) { return c.index !== undefined; }).length >= f.length; });
        var marks = [];
        row.forEach(function (r) { for (var k = 0; k < r.children.length; k++) { var c = r.children[k]; if (c.index !== undefined && root.shown(c) && c.width > 0) marks.push(c); } });
        return { home: h, det: det, act: act, marks: marks };
    }
    function measure(tag) {
        var b = root.banner(), o = { win: [app.width, app.height], ok: !!b };
        if (b) {
            var box = null;
            for (var q = b.det.length ? b.det[0].parent : null; q && !box; q = q.parent) if (q.activeFocusOnTab === true) box = q;
            var hero = box ? root.rect(box) : null;
            o.featured = app.featured.length; o.hero = b.home.hero ? b.home.hero.id : null;
            o.details = b.det.map(root.rect); o.action = b.act.map(root.rect); o.marks = b.marks.map(root.rect); o.banner = hero;
            o.covered = [];
            b.det.concat(b.act).forEach(function (btn, n) { b.marks.forEach(function (m) { if (root.hit(root.rect(btn), root.rect(m))) o.covered.push(n < b.det.length ? "Details" : "Install"); }); });
            // whole: inside the banner, and no text of the button is cut
            o.whole = hero !== null && b.det.length === 1 && b.act.length === 1 && b.det.concat(b.act).every(function (btn) {
                return root.inside(root.rect(btn), hero) && btn.width >= Math.floor(btn.implicitWidth) - 1
                    && root.all(btn, function (t) { return root.isText(t) && root.shown(t) && String(t.text).length > 0; }).every(function (t) { return !root.cut(t); }); });
            o.label = b.det.length ? String(b.det[0].text) : "";
        }
        root.say(tag, o);
    }
    // what Install was asked for (mock mode: the Store works the change out, or queues it; nothing is installed)
    property var asked: []
    Connections { target: app
        function onPreviewForChanged() { if (app.previewFor) root.asked = root.asked.concat([String(app.previewFor)]); }
        function onTxQueueChanged() { app.txQueue.forEach(function (j) { root.asked = root.asked.concat([String(j.id)]); }); }
        function onTxCurChanged() { if (app.txCur) root.asked = root.asked.concat([String(app.txCur.id)]); }
    }
    function state() { var h = root.home(); return { hero: h && h.hero ? h.hero.id : null, page: app.page, detail: app.detailApp ? app.detailApp.id : null, asked: root.asked }; }
    property int at0: 0
    property var plan: [
        [500, function () { Bus.storeOpen = true; }],
        [function () { return app.featured.length > 0 && root.banner() !== null && root.banner().det.length > 0; }, function () { root.say("ready", { n: app.featured.length }); }, 3]
%s
        [300, function () { Qt.quit(); }]
    ]
"""


def store_plan():
    out = []
    for w, h in SIZES:
        tag = "%dx%d" % (w, h)
        out.append('        ,[100, function () { root.resize(app, "storeOpen", %d, %d); }]' % (w, h))
        out.append('        ,[function () { return app.width === %d && app.page === "home" && root.banner() !== null && root.banner().det.length > 0; }, function () { root.measure("m-%s"); }, 4]' % (w, tag))
        if (w, h) in ((940, 600), (860, 560)):
            # real clicks near the left end, in the middle and near the right end of Details: each opens THIS app's page; then back
            for at in (0, 1, 2):
                out.append('        ,[100, function () { var b = root.banner(); root.say("pre-%s-%d", root.state()); if (b.det.length) root.click(app, root.rect(b.det[0]), %d); }]' % (tag, at, at))
                out.append('        ,[400, function () { root.say("det-%s-%d", root.state()); if (app.detailApp) app.closeDetail(); }]' % (tag, at))
                out.append('        ,[function () { return app.page === "home" && root.banner() !== null && root.banner().act.length > 0; }, function () { root.say("home-%s-%d", root.state()); }, 3]' % (tag, at))
    # the run's last act, at the smallest size: a real click near the right end of Install (the end the shelf lay on) asks for THIS app
    out.append('        ,[100, function () { var b = root.banner(); root.say("pre-act", root.state()); if (b.act.length) root.click(app, root.rect(b.act[0]), 2); }]')
    out.append('        ,[600, function () { root.say("act", root.state()); }]')
    return "\n".join(out) + "\n        ,"


def lang_env(lang):
    return {} if lang == "en" else {"NYXUS_LANG": lang, "NYXUS_SHELL_I18N_DIR": B.TREE["dir"] / "i18n", "QT_QPA_GENERIC_PLUGINS": "nyxustranslator"}


def part_store(P):
    for lang, word in (("en", "Details"),):        # English only: the other languages are left out on the owner's word (Dec 23)
        with B.room("store-" + lang) as w:
            (w / "h/.config/nyxus/settings.json").write_text(LOOK)
            B.link(w, "python3")
            rows, log = B.qml(w, "store_" + lang, STORE % (json.dumps(SIZES), store_plan()), 100, STORE_MODE="mock", **lang_env(lang))
            tags = ["m-%dx%d" % s for s in SIZES]
            if not B.got_all(P, rows, ["ready"] + tags, log, "store, " + lang):
                continue
            P.ok(rows["m-1180x760"].get("label") == word, "%s: the Store speaks it (%s)" % (lang, word), rows["m-1180x760"].get("label"))
            for t in tags:
                r = rows[t]
                P.ok(r.get("ok") and r["win"] == [int(x) for x in t[2:].split("x")], "%s %s: the window has that size" % (lang, t[2:]), r.get("win"))
                P.ok(r.get("ok") and r["covered"] == [], "%s %s: nothing of the shelf lies on Install or Details" % (lang, t[2:]), {k: r.get(k) for k in ("covered", "details", "action", "marks")})
                P.ok(r.get("ok") and r["whole"], "%s %s: Install and Details are whole" % (lang, t[2:]), {k: r.get(k) for k in ("details", "action", "banner")})
            for t in ("940x600", "860x560"):
                for at, where in enumerate(("left end", "middle", "right end")):
                    pre, det, home = (rows.get("%s-%s-%d" % (k, t, at)) for k in ("pre", "det", "home"))
                    P.ok(pre and det and home and pre["hero"] and det["detail"] == pre["hero"] and home["hero"] == pre["hero"],
                         "%s %s: a real click on the %s of Details opens the featured app's page, and the banner has not moved on" % (lang, t, where), (pre, det, home))
            pre, act = rows.get("pre-act"), rows.get("act")
            P.ok(pre and act and pre["hero"] and act["hero"] == pre["hero"] and act["asked"] and set(act["asked"]) == {pre["hero"]},
                 "%s 860x560: a real click on the right end of Install asks for the featured app, and the banner does not move on" % lang, (pre, act))



# ══ CLOCK ════════════════════════════════════════════════════════════════════════════════════════════════════════
EU = [("London", 0), ("Lisbon", 0), ("Dublin", 0), ("Paris", 60), ("Berlin", 60), ("Madrid", 60), ("Rome", 60), ("Amsterdam", 60), ("Vienna", 60), ("Prague", 60), ("Warsaw", 60), ("Stockholm", 60)]
LINE = [("Kiritimati", 840), ("Pago Pago", -660), ("Kolkata", 330), ("Kathmandu", 345), ("Lord Howe Island", 660), ("St. John's", -210), ("New York", -300)]
WORLD = [("Honolulu", -600), ("Anchorage", -540), ("Los Angeles", -480), ("Vancouver", -480), ("Denver", -420), ("Mexico City", -360), ("Chicago", -360), ("New York", -300),
         ("Toronto", -300), ("Caracas", -240), ("São Paulo", -180), ("Buenos Aires", -180), ("Reykjavik", 0), ("London", 0), ("Lagos", 60), ("Paris", 60), ("Cairo", 120),
         ("Johannesburg", 120), ("Moscow", 180), ("Dubai", 240), ("Karachi", 300), ("Kolkata", 330), ("Dhaka", 360), ("Bangkok", 420), ("Singapore", 480), ("Shanghai", 480),
         ("Tokyo", 540), ("Sydney", 660), ("Auckland", 780), ("Thiruvananthapuram", 330)]
SETS = {"one": [("Tokyo", 540)], "five": [EU[0], EU[3], EU[4], EU[5], EU[6]], "seven": LINE, "twelve": EU, "thirty": WORLD,
        "onezone": [("Town %d" % (i + 1), 60) for i in range(30)],
        "long": [("San Francisco de Macorís", -240), ("Santa Cruz de la Sierra", -240), ("Thiruvananthapuram", 330), ("Sri Jayawardenepura Kotte", 330), ("X", 330)]}
COMPARE = [-720, -480, -240, 0, 240, 480, 720]
CLOCK = COMMON + r"""
    ClockApp { id: app }
    property var sets: %s
    function plant(name) {
        var l = root.sets[name], base = [], zones = [];
        for (var i = 0; i < l.length; i++) { base.push({ zone: "T/" + name + i, city: l[i][0], utc: l[i][1], abbr: "" }); zones.push("T/" + name + i); }
        app.labels = ({}); app.zoneBase = base; app.zones = zones; app.worldSel = -1;
    }
    function sky(tag) {
        var dome = root.all(app.contentItem, function (i) { return i.pts !== undefined && i.y0 !== undefined && i.place !== undefined; })[0];
        if (!dome) { root.say(tag, { dome: false }); return; }
        var D = root.rect(dome), stage = root.rect(dome.parent), o = { dome: root.shown(dome), cities: app.cities.length };
        var hours = [Qt.formatTime(new Date(2000, 0, 1, 6, 0), app.h12 ? "h AP" : "HH:mm"), Qt.formatTime(new Date(2000, 0, 1, 20, 0), app.h12 ? "h AP" : "HH:mm")];
        var texts = root.all(dome, function (i) { return root.isText(i) && root.shown(i) && String(i.text).length > 0 && i.width > 0; });
        var names = texts.filter(function (t) { return hours.indexOf(String(t.text)) < 0; }), hrs = texts.filter(function (t) { return hours.indexOf(String(t.text)) >= 0; });
        // a point: the dot of 7 px round the place of an item that has a tone and is lit or not
        var dots = root.all(dome, function (i) { return i.tone !== undefined && i.lit !== undefined && root.shown(i); }).map(function (i) { var r = root.rect(i); return { x: r.x - 3, y: r.y - 3, w: 7, h: 7 }; });
        var you = root.all(dome, function (i) { return i.border !== undefined && i.border.width === 1.5 && i.radius === 5.5 && root.shown(i); }).map(root.rect);
        // what is drawn of a name: its place, as wide as its characters are when they fit
        function box(t) { var r = root.rect(t); r.w = Math.min(r.w, Math.ceil(t.contentWidth)); if (t.horizontalAlignment === Text.AlignRight) r.x += Math.round(t.width) - r.w; return r; }
        var B = names.map(box), onName = 0, out = [], onHour = 0, onDot = 0, onYou = 0, told = 0, most = 0;
        for (var a = 0; a < B.length; a++) {
            for (var b = a + 1; b < B.length; b++)
                // the two halves of one line ("London, Paris" and "+10") stand side by side: they touch, they do not overlap
                if (root.hit(B[a], B[b])) onName++;
            if (!root.inside(B[a], D) || !root.inside(B[a], stage)) out.push(String(names[a].text));
            hrs.forEach(function (h) { if (root.hit(B[a], root.rect(h))) onHour++; });
            dots.forEach(function (d) { if (root.hit(B[a], d)) onDot++; });
            you.forEach(function (d) { if (root.hit(B[a], d)) onYou++; });
            var s = String(names[a].text), m = /^\+(\d+)$/.exec(s);
            if (m) told += Number(m[1]); else { var k = s.split(", ").length; told += k; most = Math.max(most, k); }
        }
        // the rest of the stage (the time, the compare slider and its buttons) and the sky do not share a pixel
        var beside = 0, kids = dome.parent.children;
        for (var q = 0; q < kids.length; q++) { var c = kids[q]; if (c === dome || !root.shown(c)) continue; var r = root.rect(c);
            if (r.w >= stage.w - 2 && r.h >= stage.h - 2) continue;          // the glass itself
            if (root.hit(r, D)) beside++; }
        // every city is in the list under the sky
        var list = root.all(app.contentItem, function (i) { return i.contentHeight !== undefined && i.boundsBehavior !== undefined && root.shown(i); });
        var inList = 0;
        if (list.length) { var seen = {}; root.walk(list[list.length - 1], function (i) { if (root.isText(i)) seen[String(i.text)] = true; });
            app.cities.forEach(function (c) { if (seen[c.city]) inList++; }); }
        o.names = B.length; o.onName = onName; o.outside = out; o.onHour = onHour; o.onDot = onDot; o.onYou = onYou; o.told = told; o.most = most; o.beside = beside; o.inList = inList; o.dots = dots.length;
        o.cut = names.filter(function (t) { return /^\+\d+$/.test(String(t.text)) && root.cut(t); }).length;
        root.say(tag, o);
    }
    property var plan: [
        [500, function () { Bus.clockAppOpen = true; }],
        [1200, function () { root.resize(app, "clockAppOpen", 980, 640); }],
        [function () { return app.width === 980; }, function () { app.page = "world"; app.minuteMs = Date.UTC(2026, 11, 23, 17, 53); root.say("ready", { w: app.width, h: app.height }); }, 3]
%s
        [200, function () { Qt.quit(); }]
    ]
"""


def clock_plan(names):
    out = []
    for name in names:
        out.append('        ,[60, function () { root.plant("%s"); app.compareMin = %d; }]' % (name, COMPARE[0]))
        for c in COMPARE:
            out.append('        ,[60, function () { app.compareMin = %d; }], [90, function () { root.sky("%s@%d"); }]' % (c, name, c))
    return "\n".join(out) + "\n        ,"


def part_clock(P):
    with B.room("clock") as w:
        (w / "h/.config/nyxus/settings.json").write_text(LOOK)
        rows, log = B.qml(w, "clock", CLOCK % (json.dumps(SETS), clock_plan(list(SETS))), 100)
        tags = ["%s@%d" % (n, c) for n in SETS for c in COMPARE]
        if not B.got_all(P, rows, ["ready"] + tags, log, "clock"):
            return
        for n in SETS:
            rs = [rows["%s@%d" % (n, c)] for c in COMPARE]
            where = lambda key, bad: ["%+d h: %s" % (c / 60, r.get(key)) for c, r in zip(COMPARE, rs) if bad(r.get(key))]
            many = "%d cities%s" % (len(SETS[n]), " in one zone" if n == "onezone" else " with long names" if n == "long" else "")
            P.ok(all(r.get("dome") and r["cities"] == len(SETS[n]) and r["names"] > 0 for r in rs), "%s: the sky is shown and names its cities, compared from -12 h to +12 h" % many, where("names", lambda v: not v))
            P.ok(not where("onName", bool), "%s: no name lies on another name" % many, where("onName", bool))
            P.ok(not where("outside", bool), "%s: no name leaves the sky (so none is on the page's buttons or its rows)" % many, where("outside", bool))
            P.ok(not where("onHour", bool), "%s: no name lies on the two hours under the horizon" % many, where("onHour", bool))
            P.ok(not where("onDot", bool) and not where("onYou", bool), "%s: no name lies on a point or on your ring" % many, where("onDot", bool) + where("onYou", bool))
            P.ok(not where("beside", bool), "%s: the sky and the controls beside it do not share a pixel" % many, where("beside", bool))
            P.ok(all(r["told"] == len(SETS[n]) for r in rs), "%s: every city is told in the sky, by name or in a +N" % many, where("told", lambda v: v != len(SETS[n])))
            P.ok(all(r["most"] <= 3 and r["cut"] == 0 for r in rs), "%s: a spot names three cities at most, and its +N is never cut" % many, where("most", lambda v: v > 3) + where("cut", bool))
            P.ok(all(r["inList"] == len(SETS[n]) for r in rs), "%s: every city is in the list" % many, where("inList", lambda v: v != len(SETS[n])))
            P.ok(all(r["dots"] <= len(SETS[n]) for r in rs) and (n != "onezone" or all(r["dots"] == 1 for r in rs)), "%s: cities on one spot share one point" % many, where("dots", lambda v: True))


# ══ SYSTEM MONITOR ═══════════════════════════════════════════════════════════════════════════════════════════════
# eight programs; each sample gives them another order (B falls from 2nd to last, a new one takes the top ...)
def sample(order, drop=(), disk=None):
    procs = [{"pid": 1000 + ord(n), "ppid": 1, "name": "prog" + n, "cmd": "/usr/bin/prog" + n, "user": "me", "state": "S", "cpu": 95.0 - 10 * i, "rssKb": 900000 - 1000 * i,
              "threads": 1, "nice": 0, "startEpoch": 1, **(disk.get(n, {}) if disk else {})}
             for i, n in enumerate(order) if n not in drop]
    return {"host": "h", "ncpu": 8, "nproc": len(procs), "dt": 2, "procs": procs}


SAMPLES = ["ABCDEFGH", "FACBDEGH", "GFAECDBH", "HGFEDCAB", "DHGFECAB", "ACDEFGHB"]
SYSMON = COMMON + r"""
    Sysmon { id: app }
    property var samples: %s
    property var gone: %s
    property var back: %s
    property var live: %s
    property var disk: %s
    property var first: []
    property var keep: null
    function cells() { return root.all(app.contentItem, function (i) { return i.big !== undefined && i.who !== undefined && i.p !== undefined && root.shown(i); }); }
    function cellNow(tag) {
        var o = { alive: false };
        try { o.who = String(root.keep.who); o.pid = root.keep.p ? root.keep.p.pid : null; o.focus = root.keep.activeFocus === true; o.name = root.acc(root.keep);
              o.gone = !!(root.keep.p && root.keep.p.gone); o.alive = root.keep.who !== undefined; } catch (e) { o.err = String(e); }
        var c = root.cells(); o.cells = c.map(function (i) { return String(i.who); }); o.same = c.length === root.first.length && c.every(function (i, n) { return i === root.first[n]; });
        o.tab = app.tab; o.sel = app.selPid;
        root.say(tag, o);
    }
    property var plan: [
        [500, function () { Bus.sysmonOpen = true; }],
        [800, function () { root.resize(app, "sysmonOpen", 1200, 780); }],
        [function () { return app.width === 1200; }, function () { app.ingest(root.samples[0]); }, 3],
        [function () { return root.cells().length >= 3; }, function () { root.first = root.cells(); root.keep = root.first[1]; root.keep.forceActiveFocus(); root.cellNow("s0"); }, 2]
%s
        // the program ends while the keyboard is on its cell: Enter opens nothing
        ,[120, function () { app.ingest(root.gone); }], [150, function () { root.cellNow("gone"); ev.keyClick(Qt.Key_Return, Qt.NoModifier, -1); }], [200, function () { root.cellNow("gone-enter"); }]
        // it is there again: Enter opens THAT program
        ,[120, function () { app.ingest(root.back); }], [150, function () { root.cellNow("back"); ev.keyClick(Qt.Key_Return, Qt.NoModifier, -1); }], [300, function () { root.cellNow("enter"); }]
        // the keyboard is elsewhere: the order follows the samples
        ,[100, function () { app.tab = "Overview"; app.contentItem.forceActiveFocus(); }], [200, function () { app.ingest(root.live); }],
        [200, function () { root.say("live", { cells: root.cells().map(function (i) { return String(i.who); }), focus: root.cells().some(function (i) { return i.activeFocus; }) }); }]
        // Disk: a program whose disk figures cannot be read is not listed
        ,[100, function () { app.topKind = 2; app.ingest(root.disk); }],
        [250, function () { root.say("disk", { cells: root.cells().map(function (i) { return root.acc(i); }) }); }],
        [200, function () { Qt.quit(); }]
    ]
"""


def part_sysmon(P):
    with B.room("sysmon") as w:
        (w / "h/.config/nyxus/settings.json").write_text(LOOK)
        steps = "\n".join('        ,[120, function () { app.ingest(root.samples[%d]); }], [150, function () { root.cellNow("s%d"); }]' % (i, i) for i in range(1, len(SAMPLES)))
        disk = {"A": {"rBps": 9000, "wBps": 0}, "C": {"rBps": 100, "wBps": 50}}        # the others: no reading at all
        body = SYSMON % (json.dumps([sample(o) for o in SAMPLES]), json.dumps(sample(SAMPLES[-1], drop="B")), json.dumps(sample("CABDEFGH")),
                         json.dumps(sample("HGFEDCBA")), json.dumps(sample("BACDEFGH", disk=disk)), steps)
        rows, log = B.qml(w, "sysmon", body, 100)
        tags = ["s%d" % i for i in range(len(SAMPLES))]
        if not B.got_all(P, rows, tags + ["gone", "gone-enter", "back", "enter", "live", "disk"], log, "sysmon"):
            return
        s0 = rows["s0"]
        P.ok(s0["alive"] and s0["focus"] and s0["who"] == "progB" and s0["cells"][:2] == ["progA", "progB"], "the keyboard is put on the second cell (progB)", s0)
        for t in tags[1:]:
            r = rows[t]
            P.ok(r["alive"] and r["same"], "%s: the cells are the same items as before the sample" % t, r)
            P.ok(r["alive"] and r.get("focus"), "%s: the keyboard is still on its cell" % t, r)
            P.ok(r["alive"] and r.get("who") == "progB" and r.get("pid") == s0["pid"], "%s: that cell still stands for progB" % t, r)
        g, ge = rows["gone"], rows["gone-enter"]
        P.ok(g["alive"] and g.get("focus") and g.get("who") == "progB" and g.get("gone") and "progB" in g.get("name", "") and "not running" in g.get("name", ""),
             "progB ended: its cell says so, to a screen reader too, and keeps the keyboard", g)
        P.ok(ge["tab"] == "Overview" and ge["alive"] and ge.get("focus"), "Enter on a program that ended opens nothing", ge)
        b, e = rows["back"], rows["enter"]
        P.ok(b["alive"] and b.get("focus") and not b.get("gone") and b.get("who") == "progB" and b["cells"][0] != "progC", "progB runs again: the held cell shows its figures, the order is still held", b)
        P.ok(e["tab"] == "Processes" and e["sel"] == s0["pid"], "Enter on the held cell opens progB, the program that was read there", e)
        lv = rows["live"]
        P.ok(lv["cells"][:3] == ["progH", "progG", "progF"] and not lv["focus"], "with the keyboard elsewhere the cells follow the samples", lv)
        dk = rows["disk"]["cells"]
        P.ok(len(dk) == 2 and dk[0].startswith("progA") and dk[1].startswith("progC"), "Disk: only programs with a reading are listed", dk)


ALL = {"store": part_store, "clock": part_clock, "sysmon": part_sysmon}


def main():
    work, bad = pathlib.Path(tempfile.mkdtemp(prefix="t145-")), 0
    try:
        B.TREE["qs"] = B.real("qs")
        if not B.TREE["qs"]:
            print("test_t0145_live: SKIP, Quickshell is not installed")
            return 77
        B.TREE["dir"] = work / "tree"
        shutil.copytree(QS, B.TREE["dir"], ignore=shutil.ignore_patterns("__pycache__", "*.bak*", ".git", "archive", "tests"))
        B.HEAD = B.HEAD.replace('import QtQuick\n', 'import QtQuick\nimport QtTest\n', 1)
        for name, fn in ALL.items():
            if ONLY and name not in ONLY:
                continue
            P = B.Part(name, name)
            try:
                fn(P)
            except Exception:
                P.ok(False, "the part ran to its end", traceback.format_exc())
            print("== " + name + "\n" + "\n".join(P.rows), flush=True)
            bad += P.bad
    finally:
        shutil.rmtree(work, ignore_errors=True)
    print("\ntest_t0145_live: %s (%d failed)" % ("PASS" if not bad else "FAIL", bad))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
