#!/usr/bin/env python3
"""T-0218: every page of System Monitor opens on ONE large reading, as its Overview does, and what it says is true.

  text    what the files must say (no shell is started): one part draws the large reading, for every page about a thing
          that can be measured; several readings added together are added sample by sample, and a table keeps the columns
          it has room for (both run with node)
  plain, small, large, both, bare
          the real window is built from the tree in a throwaway home (Qt's offscreen platform: no display, no bus, no
          live compositor), given samples of a made-up machine, and MEASURED. All eleven pages at 1280 x 800, in the
          smallest window (940 x 620), and at both sizes with larger text and High contrast:
            - every text is whole: only a name, a path or a command from outside may end in "..."
            - nothing runs over the edge of its card, no text stands on another one, and what stands outside a graph does
              not touch its scale
            - a table's cells stand under their headings, and its last column ends inside the list
            - figures that stand in one row are written at one size
            - a graph's key names the line it stands for, by the way that line is drawn
          and with real key presses and real clicks:
            - every page's large reading is the figure of the sample, in its own unit
            - cards that stand side by side start and end level
            - Network: a click or the arrow keys choose an interface, and the large card tells that one; one that is
              unplugged leaves all of them together
            - Power on the mains: the reading is the parts that tell their own draw, added, and so is its line
            - a machine with nothing to read says so in plain words on every page; many drives scroll and leave the list
              of file systems its place; a graphics card that sleeps says so once
            - readings over their limits: the scale of a share ends at 100 %, and the Overview does not say "all clear"
            - at every size: five drives, two graphics cards and every reading over its limit are whole and in their place,
              and a list longer than its card runs on to the card's line and has the system's scroll mark

Run: python3 -I -B tests/test_t0218_pages.py [text|plain|small|large|both|bare] [--tree DIR]     (exit 0 = PASS; about a minute)
"""
import importlib.util, json, pathlib, re, shutil, subprocess, sys, tempfile, traceback

HERE = pathlib.Path(__file__).resolve().parent
ARGS = sys.argv[1:]
QS = pathlib.Path(ARGS[ARGS.index("--tree") + 1]).resolve() if "--tree" in ARGS else HERE.parent / "quickshell"
ONLY = [a for i, a in enumerate(ARGS) if not a.startswith("--") and (i == 0 or ARGS[i - 1] != "--tree")]
_spec = importlib.util.spec_from_file_location("t90_bench", HERE / "test_audit_pack_data_safety.py")
B = importlib.util.module_from_spec(_spec)      # the bench: a sealed PATH, a home, one run of the real tree
_spec.loader.exec_module(B)

LOOK = '{"schema_version":5,"look_set":"ice","sky_glass":true,"glass_rich":true,"accent_tone":"orchid","theme_black_glass":true,"theme_wear":3%s}'
TABS = ["CPU", "Memory", "Storage", "Network", "GPU", "Thermal", "Power"]
G = 1048576                                     # one GiB in KiB


# ══ a made-up machine: no name, address or figure in it is anyone's ════════════════════════════════════════════════
def machine(**more):
    gpu = dict(present=True, vendor="nvidia", asleep=False, slot="0000:01:00.0", name="NVIDIA GeForce RTX 4060", utilPct=43, memUsedMb=3112, memTotalMb=8188, tempC=57, powerW=24.4,
               powerLimitW=115, clockMhz=1680, maxClockMhz=2475)
    fs = [dict(mount=m, dev=d, disk="nvme0n1", fstype=t, totalKb=a * G, usedKb=b * G, freeKb=(a - b) * G, readOnly=False, pct=round(100 * b / a, 1), inodePct=None)
          for m, d, t, a, b in (("/", "/dev/nvme0n1p2", "btrfs", 930, 572), ("/home", "/dev/nvme0n1p3", "btrfs", 600, 262), ("/run/media/Backup", "/dev/sda1", "ext4", 3700, 2930))]
    dev = [dict(name="nvme0n1", rBps=14200000, wBps=5100000, rIops=212, wIops=96, busyPct=6), dict(name="sda", rBps=210000, wBps=800000, rIops=4, wIops=11, busyPct=1)]
    net = [dict(name=n, kind=k, up=u, rxBps=r, txBps=t, rxTotal=48600000000 if u else 0, txTotal=6600000000 if u else 0, speedMbps=s, wifiQual=q)
           for n, k, u, r, t, s, q in (("enp5s0", "ether", True, 8100000, 780000, 1000, -1), ("wlan0", "wifi", True, 74600, 15500, -1, 58), ("virbr0", "ether", False, 0, 0, -1, -1))]
    sens = [dict(chip=a, label=b, c=c) for a, b, c in (("k10temp", "Tctl", 71), ("amdgpu", "edge", 56), ("nvme", "Composite", 41), ("spd5118", "DIMM 1", 47), ("iwlwifi_1", "temp1", 43), ("acpitz", "Board", 52))]
    procs = [dict(pid=2101337 + i, ppid=1, name="prog" + c, cmd="/usr/bin/prog" + c, user="me", state="S", cpu=round(12.8 / (1 + i), 1), rssKb=(2300 - 190 * i) * 1024, threads=4, nice=0, startEpoch=1, rBps=490000, wBps=0)
             for i, c in enumerate("ABCDEFGHIJ")]
    d = dict(host="box", user="me", kernel="7.3.10", uptimeSecs=41872, dt=2, ncpu=16, nproc=412, procs=procs,
             cpu=dict(pct=37.4, available=True, split=dict(user=23.2, system=7.9, nice=2.2, iowait=3.0, irq=1.1, steal=0, idle=62.6), cores=[20 + 5 * (i % 9) for i in range(16)], load=[3.4, 2.71, 2.38],
                      threads=1964, ctxtPerSec=21400, intrPerSec=9800, forkPerSec=12),
             mem=dict(available=True, totalKb=32 * G, usedKb=int(18.6 * G), availKb=int(13.4 * G), pct=58.1, freeKb=3 * G, buffersKb=410000, cachedKb=10 * G, shmemKb=700000, swapTotalKb=16 * G, swapUsedKb=2 * G, swapPct=12.5,
                      zram=dict(present=False)),
             psi=dict(available=True), gpu=gpu, gpus=[gpu],
             disk=dict(devices=dev, rBps=14410000, wBps=5900000, fs=fs, pct=61.5, usedKb=572 * G, totalKb=930 * G),
             net=dict(ifaces=net, rxBps=8174600, txBps=795500, conns=dict(available=True, established=42, listen=12)),
             temps=dict(cpuC=71, hottest=dict(name="Tctl", c=71), sensors=sens, available=True),
             fans=dict(available=True, fans=[dict(chip="x", id="fan1", label="Processor Fan", rpm=3120, maxRpm=6800), dict(chip="x", id="fan2", label="Video Fan", rpm=2890, maxRpm=6800)]),
             power=dict(available=True, batteries=[dict(name="BAT0", status="Discharging", pct=78, watts=43.6, energyWh=53.7, fullWh=68.8, designWh=72, healthPct=95.6, cycles=112, voltage=12.4, etaSecs=4680)],
                        mains=[dict(name="AC", online=False)], onAc=False, packageW=11.2),
             cpuInfo=dict(model="Example 16", logical=16, physical=8, freqMhz=[3300] * 16, maxMhz=5100), diskInfo=dict(nvme0n1=dict(model="Example 1TB", sizeKb=931 * G), sda=dict(model="Example 4TB", sizeKb=3726 * G, rotational=True, removable=True)))
    d.update(more)
    return d


def mains():                                    # plugged in and charging: the parts that tell their own draw are the reading
    d = machine()
    d["power"]["batteries"][0].update(status="Charging", watts=45.2)
    d["power"].update(onAc=True, mains=[dict(name="AC", online=True)])
    return d


def unplugged():                                # the wired interface has gone, as when a dock is taken off
    d = machine()
    d["net"]["ifaces"] = d["net"]["ifaces"][1:]
    return d


def many():
    d = machine()
    d["disk"]["devices"] += [dict(d["disk"]["devices"][1], name=n) for n in ("sdb", "sdc", "nvme1n1")]
    d["disk"]["fs"] += [dict(d["disk"]["fs"][1], mount="/mnt/volume%d" % i) for i in range(12)]
    return d


def two():                                      # a graphics card that works beside one that sleeps (and has no history yet)
    d = machine()
    d["gpus"] = [dict(present=True, vendor="intel", asleep=False, slot="0000:00:02.0", name="Example Graphics", utilPct=12, clockMhz=650, maxClockMhz=1400, tempReason="this card tells no heat", powerReason="root only"),
                 dict(d["gpu"], id="card2", asleep=True, slot="0000:02:00.0", utilPct=None, memUsedMb=None, tempC=None, powerW=None, clockMhz=None, utilReason="asleep", memUsedReason="asleep", tempReason="asleep", powerReason="asleep", clockReason="asleep")]
    d["gpu"] = d["gpus"][0]
    return d


def hot():                                      # every reading the alerts watch stands over its limit
    d = machine()
    d["cpu"]["pct"], d["mem"]["pct"], d["temps"]["cpuC"] = 97, 94.1, 91
    d["temps"]["hottest"], d["temps"]["sensors"][0]["c"] = dict(name="Tctl", c=91), 91
    d["disk"].update(pct=96.2); d["disk"]["fs"][0].update(pct=96.2)
    return d


# what the window lists beside its samples: services, what starts, the connections, the programs on a graphics card
LISTS = dict(
    svc=dict(ok=True, available=True, rows=[dict(scope=sc, name=n + ".service", desc="It does one thing", active=a, sub=s, enabled="enabled", pid=p, memKb=9000, result="")
                                            for n, a, s, p, sc in (("alpha", "failed", "failed", None, "system"), ("beta", "active", "running", 2101999, "system"), ("gamma", "active", "running", 2102001, "user"))]),
    startupApps=dict(ok=True, userDir="", rows=[dict(name="prog" + c, exec="/usr/bin/prog" + c, comment="Example app", enabled=c == "A", file="prog%s.desktop" % c, path="/etc/xdg/prog%s.desktop" % c, scope=sc, onlyShowIn="") for c, sc in (("A", "user"), ("B", "system"))]),
    session=dict(ok=True, mode="lua", rows=[dict(program="prog" + c, cmd="/usr/bin/prog%s --from the session" % c, file="/x/hyprland.lua", line=40 + i) for i, c in enumerate("ABC")]),
    connData=dict(ok=True, total=54, byPid={}, rows=[dict(proto="tcp", local="192.0.2.24:401%02d" % i, remote="203.0.113.%d:443" % i, state="ESTABLISHED", pid=2101337 + i, proc="prog" + c) for i, c in enumerate("ABC")]),
    addrs=dict(enp5s0=dict(v4=["192.0.2.24/24"], mac="02:00:5e:10:00:01"), wlan0=dict(v4=["192.0.2.61/24"], mac="02:00:5e:10:00:02")),
    gpuProcData=dict(ok=True, available=True, asleep=False, drm=dict(rows=[]), procs=[dict(pid=2101400 + i, type="G", sm=v, name="prog" + c, memMb=m) for i, (c, v, m) in enumerate((("A", 27, 1840), ("B", 8, 212)))]))
# words that come from outside: names, paths, commands, addresses. Only these may end in "..."
OUTSIDE = ("prog", "Example", "one thing", "/usr/", "/dev/", "/run/", "/home", "192.0.2.", "203.0.113.", "hyprland.lua", "k10temp", "iwlwifi", "spd5118", "amdgpu", "acpitz", "nvme ")


def bare():                                     # nothing that can be measured but the processor and the memory
    return machine(gpu=dict(present=False), gpus=[], disk=dict(devices=[], fs=[]), net=dict(ifaces=[]), fans=dict(available=False, fans=[]), power=dict(available=True, batteries=[], mains=[]),
                   temps=dict(cpuC=None, hottest=None, hottestReason="no sensor is readable here", sensors=[], available=False, reason="no sensor is readable here"))


BODY = r"""
    Sysmon { id: app }
    property var sets: %s
    function shown(i) { for (var p = i; p; p = p.parent) if (!p.visible || p.opacity === 0) return false; return true; }
    function walk(i, f) { if (!i) return; f(i); var c = i.children || []; for (var k = 0; k < c.length; k++) root.walk(c[k], f); }
    function all(top, test) { var o = []; root.walk(top, function (i) { try { if (root.shown(i) && test(i)) o.push(i); } catch (e) {} }); return o; }
    function rect(i) { var p = i.mapToItem(null, 0, 0); return { x: Math.round(p.x), y: Math.round(p.y), w: Math.round(i.width), h: Math.round(i.height) }; }
    function isText(i) { return i.text !== undefined && i.font !== undefined && i.elide !== undefined && String(i.text).trim().length > 0; }
    function cut(t) { return t.truncated === true || Math.floor(t.contentWidth) > Math.ceil(t.width) + 1; }
    function texts(i) { return root.all(i, root.isText); }
    TestEvent { id: ev }
    function click(i, at) { var p = i.mapToItem(app.contentItem, at === undefined ? i.width / 2 : at, i.height / 2); ev.mouseClick(app.contentItem, p.x, p.y, Qt.LeftButton, Qt.NoModifier, -1); }
    function key(k) { ev.keyClick(k, Qt.NoModifier, -1); }
    function resize(w, h) { Bus.sysmonOpen = false; app.minimumSize = Qt.size(200, 200); app.implicitWidth = w; app.implicitHeight = h; Bus.sysmonOpen = true; }

    readonly property var isReading: function (i) { return i.besideAt !== undefined && i.roomUnit !== undefined; }
    readonly property var isKey: function (i) { return i.swatch !== undefined && i.line !== undefined && i.value !== undefined; }
    readonly property var isCard: function (i) { return i.capNow !== undefined && i.markGlyph !== undefined || i.kicker !== undefined && i.partsShare !== undefined; }
    readonly property var isChart: function (i) { return i.spanMs !== undefined && i.floorMax !== undefined && i.series !== undefined; }
    readonly property var isRow: function (i) { return i.room !== undefined && i.each !== undefined && i.lines !== undefined; }
    function cardOf(i) { for (var p = i; p; p = p.parent) try { if (root.isCard(p)) return p; } catch (e) {} return null; }
    // what one line of a graph reads at its newest sample, the sum when it stands for several
    function lineNow(c, n) { return c.valueAt ? c.valueAt(c.series[n], app.hist.t.length - 1) : app.hist[c.series[n].key][app.hist.t.length - 1]; }
    // what cuts off the things that stand in it (a list, a page that scrolls), between a thing and its card
    function lid(i, card) { for (var p = i.parent; p && p !== card; p = p.parent) if (p.clip === true) return p; return null; }
    // where a text is written: the place of its letters and not of the box they stand in (a large figure's box is half as
    // high again as its digits). One line: from the top of a capital to the foot of a "g", or to the base line of a figure
    function ink(t) {
        var r = root.rect(t), w = Math.round(t.contentWidth), px = t.font.pixelSize, l = t.leftPadding || 0, e = t.rightPadding || 0;
        var x = t.horizontalAlignment === Text.AlignRight ? r.x + r.w - e - w : t.horizontalAlignment === Text.AlignHCenter ? r.x + Math.round((r.w - w) / 2) : r.x + l;
        if (t.lineCount > 1) return { x: x, y: r.y, w: w, h: Math.round(t.contentHeight), t: String(t.text) };
        var base = t.mapToItem(null, 0, t.baselineOffset).y, foot = /[gjpqy,()]/.test(String(t.text)) ? 0.22 : 0;
        return { x: x, y: Math.round(base - 0.74 * px), w: w, h: Math.round((0.74 + foot) * px), t: String(t.text) };
    }
    function meet(a, b, deep) { return Math.min(a.x + a.w, b.x + b.w) - Math.max(a.x, b.x) > 1 && Math.min(a.y + a.h, b.y + b.h) - Math.max(a.y, b.y) > deep; }
    // a table: which cells of its first row do not stand under their heading, and how far its last column ends past the list
    function table() {
        var top = app.contentItem, hs = root.all(top, function (i) { return i.sortKey !== undefined && i.col !== undefined; });
        if (!hs.length) return null;
        var list = root.all(top, function (i) { return i.wide !== undefined && i.contentY !== undefined; })[0], r = root.rect(list), e = root.rect(hs[hs.length - 1]);
        var cells = root.all(list.itemAtIndex(0), function (i) { return i.width > 0; }).map(root.rect);
        var room = root.rect(list.parent.parent);          // the frame the table stands in: what holds the list may itself have been held open by it
        return { heads: hs.map(function (h) { return h.col.id; }), past: Math.max(e.x + e.w - r.x - r.w, e.x + e.w - room.x - room.w, r.x + r.w - room.x - room.w),
                 off: hs.filter(function (h) { var a = root.rect(h); return !cells.some(function (c) { return c.x === a.x && c.w === a.w; }); }).map(function (h) { return h.col.id; }) };
    }

    function page(tag) {
        var top = app.contentItem, o = { tab: app.tab, size: [app.width, app.height] }, once = function (l, x) { if (l.indexOf(x) < 0) l.push(x); };
        o.big = root.all(top, root.isReading).map(function (r) { return { t: r.text, u: r.unit, w: r.word, f: r.facts, px: r.px }; });
        o.cut = []; o.out = []; o.over = []; o.wrong = []; o.keys = 0;
        root.texts(top).forEach(function (t) { if (root.cut(t)) once(o.cut, String(t.text)); });
        root.all(top, root.isCard).forEach(function (card) {
            var b = root.rect(card), name = String(card.title || card.kicker || "?"), graphs = root.all(card, root.isChart), ts = root.texts(card), inks = [];
            ts.concat(graphs).forEach(function (x) {
                var a = x.series !== undefined ? root.rect(x) : root.ink(x), l = root.lid(x, card), c = l ? root.rect(l) : b;
                if (a.x < c.x || a.x + a.w > c.x + c.w || !l && (a.y < b.y || a.y + a.h > b.y + b.h)) once(o.out, name + ": " + (x.series !== undefined ? "its graph" : x.text));
            });
            ts.forEach(function (t) { var k = root.ink(t), l = root.lid(t, card); if (l && (k.y < root.rect(l).y || k.y + k.h > root.rect(l).y + root.rect(l).h)) return; k.g = graphs.filter(function (g) { for (var p = t; p && p !== card; p = p.parent) if (p === g) return true; return false; })[0] || null; inks.push(k); });
            for (var i = 0; i < inks.length; i++) {
                for (var j = i + 1; j < inks.length; j++) if (root.meet(inks[i], inks[j], 1)) once(o.over, name + ": " + inks[i].t + " | " + inks[j].t);
                graphs.forEach(function (g) { if (g !== inks[i].g && root.meet(inks[i], root.rect(g), 1)) once(o.over, name + ": " + inks[i].t + " | the graph"); });
                if (inks[i].g && inks[i].y + inks[i].h > root.rect(inks[i].g).y + root.rect(inks[i].g).h + 1) once(o.over, name + ": " + inks[i].t + " | under the graph");
            }
        });
        o.rows = root.all(top, root.isRow).map(function (r) { var l = []; for (var i = 0; i < r.children.length; i++) if (r.children[i].visible) l.push(root.texts(r.children[i])[1].font.pixelSize); return l; });
        o.table = root.table();
        o.levels = {}; root.all(top, root.isCard).forEach(function (c) { o.levels[String(c.title || c.kicker || "").toLowerCase()] = c.level; });
        o.cards = root.all(top, root.isCard).map(function (c) { return String(c.title || c.kicker || "").toLowerCase(); });
        // the key of a graph names its lines in the order in which they are drawn: solid, dotted, sparser
        root.all(top, root.isKey).forEach(function (k) {
            if (k.line < 0 || !root.cardOf(k)) return;
            var charts = root.all(root.cardOf(k), root.isChart).filter(function (c) { return c.series.some(function (s) { return s.label === k.label; }); });
            o.keys++;
            if (!charts.length || !charts.some(function (c) { return c.series[k.line] && c.series[k.line].label === k.label; })) o.wrong.push(k.label + " is not line " + k.line);
        });
        var cs = root.all(top, root.isChart).filter(function (c) { return c.axis; });
        o.charts = cs.map(root.rect); o.first = cs.map(function (c) { var v = root.lineNow(c, 0); return v === null || v === undefined ? null : Math.round(v * 10) / 10; });
        o.scale = cs.map(function (c) { return root.texts(c).map(function (t) { return String(t.text); }); });
        root.say(tag, o);
    }
    function interfaces() { return root.all(app.contentItem, function (i) { return i.choose !== undefined && i.extra !== undefined; })[0] || null; }
    function net(tag) {
        var l = root.interfaces(), r = root.all(app.contentItem, root.isReading)[0], c = root.cardOf(r);
        root.say(tag, { at: l.at, rows: l.count, focus: l.activeFocus, card: c.title, t: r.text, u: r.unit, facts: r.facts });
    }
    // the lists the cards hold: is there more than fits, how far above the card's line it is cut off, and does it have the scroll mark
    function lists(tag) {
        var o = [];
        root.all(app.contentItem, function (i) { return root.isCard(i) && !!i.scroll && root.shown(i.scroll); }).forEach(function (c) {
            var l = root.rect(c.scroll), b = root.rect(c), marks = 0;
            root.walk(c, function (i) { try { if (i.flick === c.scroll) marks++; } catch (e) {} });
            o.push({ card: c.title, longer: c.runOn && c.scroll.contentHeight > c.scroll.height + 1, gap: b.y + b.h - l.y - l.h, mark: marks === 1 });
        });
        root.say(tag, { lists: o });
    }
    function words(tag) { root.say(tag, { tab: app.tab, all: root.texts(app.contentItem).map(function (t) { return String(t.text); }) }); }
    property var plan: [
        [500, function () { Bus.sysmonOpen = true; }]
%s
        ,[200, function () { Qt.quit(); }]
    ]
"""


def go(steps, sets):
    return BODY % (json.dumps(sets), "\n".join("        ,[%s, function () { %s }]" % s for s in steps))


def size(w, h):
    return [(100, "root.resize(%d, %d);" % (w, h)), ('function () { return app.width === %d; }' % w, "app.ingest(root.sets.one); app.ingest(root.sets.one);")]


def tabs(tag, names):
    out = [(20, " ".join("app.%s = root.sets.%s;" % (k, k) for k in LISTS))]
    for t in names:
        out += [(20, 'app.tab = "%s";' % t), (180, 'root.page("%s-%s");' % (tag, t))]
    return out


def read_pages(P, rows, tag, big=True):
    """What holds for every page, at every size and in every setting."""
    want = {"CPU": [("37", "%")], "Memory": [("58", "%")], "Storage": [("62", "%")], "Network": [("8.2", "MB/s")], "GPU": [("43", "%")], "Thermal": [("71", "°C"), ("3120", "rpm")], "Power": [("78", "%"), ("43.6", "W")]}
    r = {k[len(tag) + 1:]: v for k, v in rows.items() if k.startswith(tag + "-")}
    bad = {t: r[t]["big"] for t in want if r[t]["tab"] != t or [(b["t"], b["u"]) for b in r[t]["big"]] != want[t] or any(b["px"] < 34 for b in r[t]["big"])}
    P.ok(not bad, "%s: every page about a thing that can be measured opens on its figure, in its own unit" % tag, bad)
    for t in r.values():
        t["cut"] = [w for w in t["cut"] if not any(o in w for o in OUTSIDE)]
    for what, msg in (("cut", "every text is whole"), ("out", "nothing runs over the edge of its card"), ("over", "no text stands on another one or on a graph"), ("wrong", "every key names the line it stands for")):
        bad = {n: v[what] for n, v in r.items() if v[what]}
        P.ok(not bad, "%s: %s, on %d pages" % (tag, msg, len(r)), bad)
    P.ok(sum(v["keys"] for v in r.values()) >= 12, "%s: and there were keys to look at" % tag, {n: v["keys"] for n, v in r.items()})
    lines = [(n, l) for n, v in r.items() for l in v["rows"]]
    P.ok(len(lines) >= 8 and all(len(set(l)) == 1 for n, l in lines), "%s: the figures of a row are written at one size" % tag, lines)
    for t, least in (("Processes", {"name", "cpu", "mem"}), ("Services", {"name", "state", "mem"})):
        b = r[t]["table"]
        P.ok(b and not b["off"] and b["past"] <= 0 and least <= set(b["heads"]), "%s %s: every cell stands under its heading, and the last column ends in the list" % (tag, t), b)


def level(P, r, what, ends=False):
    c = r["charts"]
    P.ok(len(c) >= 2 and c[0]["y"] == c[1]["y"] and (not ends or c[0]["h"] == c[1]["h"]), what, c[:2])


# ══ 1. the text ═════════════════════════════════════════════════════════════════════════════════════════════════════
def part_text(P):
    read = lambda p: re.sub(r"//[^\n]*", "", (QS / p).read_text(encoding="utf-8"))
    for t in ["Lead"] + ["Cpu" if t == "CPU" else "Gpu" if t == "GPU" else t for t in TABS]:
        s = read("sysmon/Sm%s.qml" % t)
        at, graph = s.find("SmReading {"), s.find("SmChart {")
        P.ok(0 <= at < graph, "Sm%s: the one part that draws a large reading stands before the first graph" % t, (at, graph))
    chart, win = read("sysmon/SmChart.qml"), read("Sysmon.qml")
    def fn(text, name):
        i = text.index("    function %s(" % name)
        return "function" + text[i:text.index("\n    }", i) + 6].strip()[len("function"):]
    js = "const win = { rangeSecs: 60, histNow: 100000, hist: { t: [10000, 41000, 60000, 80000, 100000], a: [9, 1, 2, null, 4], b: [9, 10, null, null, 40] } }, ch = {};\n"
    js += "".join("%s = %s;\n" % (n, fn(t, n.split(".")[1])) for n, t in (("ch.valueAt", chart), ("ch.valuesOf", chart), ("win.spanOf", win)))
    js += """const s = { keys: ["a", "b"] }, one = { key: "a" };
console.log(JSON.stringify([ch.valuesOf(s, 1).slice(1), ch.valuesOf(one, 1) === win.hist.a, ch.valuesOf({ key: "none" }, 0), win.spanOf(["a", "b"]), win.spanOf("a"), win.spanOf(["none"]), win.spanOf([])]));"""
    node = shutil.which("node")
    if not node:
        return P.skip("no node here: the sums were read but not run")
    js2 = "const Theme = { typePx: x => Math.round(x * 1.25) };\nconst colWidths = %s;\n" % fn(win, "colWidths") + """
const cols = [{ id: "name", w: 0, min: 100 }, { id: "a", w: 80 }, { id: "b", w: 40 }, { id: "c", w: 60 }], own = c => c.w;
const sum = o => Object.values(o).reduce((x, y) => x + y, 0), at = (room, keep) => colWidths(cols, room, ["b", "a"], keep || "", own);
console.log(JSON.stringify([at(600), at(300), at(260), at(260, "b"), at(100), at(100, "a"), colWidths(cols, 1000, ["b"]).a, [600, 500, 320, 310, 270].every(r => sum(at(r)) === r)]));"""
    r = subprocess.run([node, "-e", js2], capture_output=True, text=True, timeout=60)
    want = [dict(name=420, a=80, b=40, c=60), dict(name=160, a=80, c=60), dict(name=200, c=60), dict(name=160, b=40, c=60), dict(name=125, c=60), dict(name=125, a=80, c=60), 100, True]
    P.ok(r.returncode == 0 and json.loads(r.stdout or "null") == want, "a table fills its room; short of it the least telling columns step aside in their order, and the sorted one stays", r.stdout or r.stderr[-300:])
    js3 = "const win = { cpuAlert: 90, memAlert: 85, diskAlert: 90, tempAlert: 85, swapAlert: 50, battAlert: 15, hasNum: x => x !== null && x !== undefined && isFinite(x) };\nconst g = %s;\n" % fn(win, "gravity") + \
        'console.log(JSON.stringify([["cpu", 89.9, 90], ["temp", 84, 85], ["mem", 84, 85, 94.9, 95], ["fs", 89, 90, 96.9, 97], ["swap", 49, 50, 99], ["bat", 16, 15, 8, 7], ["cpu", null, undefined]].map(l => l.slice(1).map(v => g(l[0], v)))));'
    r = subprocess.run([node, "-e", js3], capture_output=True, text=True, timeout=60)
    P.ok(r.returncode == 0 and json.loads(r.stdout or "null") == [[0, 2], [0, 2], [0, 1, 1, 2], [0, 1, 1, 2], [0, 1, 1], [0, 1, 1, 2], [0, 0]], "how serious a reading is follows the alert rules' own limits", r.stdout or r.stderr[-300:])
    pages = {p: read("sysmon/%s.qml" % p) for p in ("SmOverview", "SmLead", "SmCpu", "SmMemory", "SmStorage", "SmPower")}
    P.ok(all("gravity(" in t for t in pages.values()) and win.count("win.gravity(") >= 3 and not any(re.search(r">= (?:\w+\.)*(?:cpu|mem|disk)Alert", t) for t in pages.values()), "one function says it: the alerts and every card ask it, none reckons its own", [p for p, t in pages.items() if "gravity(" not in t])
    r = subprocess.run([node, "-e", js], capture_output=True, text=True, timeout=60)
    want = [[11, 2, None, 44], True, [], {"peak": 44, "avg": 19, "n": 3}, {"peak": 4, "avg": 7 / 3, "n": 3}, None, None]
    P.ok(r.returncode == 0 and json.loads(r.stdout or "null") == want, "several readings are added sample by sample; a sample none of them has stays a gap; one alone is its own history", r.stdout or r.stderr[-300:])


# ══ 2. the pages ════════════════════════════════════════════════════════════════════════════════════════════════════
MORE = ["Overview", "Processes", "Services", "Startup"]


def look(P, name, steps, sets, need, more="", limit=90):
    """One throwaway home, one run of the real window; what it said, when it said all of it and nothing went wrong."""
    with B.room(name) as w:
        (w / "h/.config/nyxus/settings.json").write_text(LOOK % more)
        rows, log = B.qml(w, name, go(steps, dict(LISTS, **sets)), limit)
    if not B.got_all(P, rows, need, log, name):
        return None
    bad = re.findall(r"(?:TypeError|ReferenceError|Binding loop|Unable to assign|Cannot assign)[^\n]*", log)
    P.ok(not bad, "%s: nothing on any page is asked of something that is not there" % name, bad[:6])
    return rows


def part_plain(P):
    steps = size(1280, 800) + tabs("wide", TABS + MORE)
    # Network: the choice, by pointer and by keys
    steps += [(20, 'app.tab = "Network";'), (200, 'root.net("all");'),
              (50, "var l = root.interfaces(); root.click(l.itemAtIndex(1), 60);"), (150, 'root.net("click");'),
              (50, "root.key(Qt.Key_Down);"), (120, 'root.net("down");'), (50, "root.key(Qt.Key_End);"), (120, 'root.net("end");'), (50, "root.key(Qt.Key_Down);"), (120, 'root.net("stop");'),
              (50, "root.key(Qt.Key_Home);"), (120, 'root.net("home");'), (50, "root.key(Qt.Key_Down);"), (120, 'root.net("wired"); app.ingest(root.sets.unplugged);'), (200, 'root.net("gone");')]
    # Power on the mains, many drives, a graphics card that sleeps, and everything over its limit
    steps += [(20, 'app.tab = "Power"; app.ingest(root.sets.mains); app.ingest(root.sets.mains);'), (250, 'root.page("mains-Power");'),
              (20, 'app.tab = "Storage"; app.ingest(root.sets.many);'), (250, """var cards = root.all(app.contentItem, root.isCard).map(function (c) { var r = root.rect(c); r.title = c.title; return r; });
            var f = root.all(app.contentItem, function (i) { return i.contentHeight !== undefined && i.flickableDirection !== undefined && i.count === undefined; }).filter(function (i) { return i.contentHeight > i.height + 1 && i.width > 600; })[0];
            root.say("many", { cards: cards, scrolls: !!f, page: app.height }); root.page("more-Storage");"""),
              (20, 'app.tab = "GPU"; app.ingest(root.sets.two); app.ingest(root.sets.two);'), (250, 'root.page("more-GPU"); root.words("two");'),
              (20, 'app.tab = "Overview"; app.ingest(root.sets.hot); app.ingest(root.sets.hot);'), (250, 'root.page("more-Overview"); root.words("hot");')]
    rows = look(P, "plain", steps, dict(one=machine(), mains=mains(), unplugged=unplugged(), many=many(), two=two(), hot=hot()),
                ["wide-" + t for t in TABS + MORE] + ["all", "click", "down", "end", "stop", "home", "wired", "gone", "mains-Power", "many", "two", "hot", "more-Overview"])
    if not rows:
        return
    read_pages(P, rows, "wide")
    level(P, rows["wide-Thermal"], "Thermal: the two graphs start level")
    level(P, rows["wide-Power"], "Power: the two graphs start and end level", True)
    P.ok(rows["wide-Overview"]["first"][-1] == round(8174600 + 795500, 1), "Overview: Throughput's solid line is what comes in and what goes out, as its key tells", rows["wide-Overview"]["first"])
    a, c, d, e, s, h, wd, g = (rows[k] for k in ("all", "click", "down", "end", "stop", "home", "wired", "gone"))
    P.ok(a["card"] == "Every interface" and a["rows"] == 4 and a["at"] == 0 and a["t"] == "8.2", "Network: it opens on every interface together", a)
    P.ok(c["card"] == "enp5s0" and c["at"] == 1 and c["focus"] and c["t"] == "8.1" and "1000 Mb/s" in c["facts"], "a click on one: the large card tells that one, and the list has the keyboard", c)
    P.ok(d["card"] == "wlan0" and (d["t"], d["u"]) == ("74.6", "KB/s") and e["card"] == "virbr0" and s["card"] == "virbr0" and h["card"] == "Every interface", "Down, End and Home go from one to the next and stop at the ends", [d, e, s, h])
    P.ok(wd["card"] == "enp5s0" and g["card"] == "Every interface" and g["at"] == 0, "the chosen one is unplugged: all of them together again", [wd, g])
    m = rows["mains-Power"]
    P.ok([(b["t"], b["u"]) for b in m["big"]] == [("78", "%"), ("35.6", "W")] and m["first"][1] == 35.6 and not m["wrong"], "Power on the mains: the parts that tell their own draw, added; the solid line is that sum", [m["big"], m["first"], m["wrong"]])
    y = rows["many"]
    files = [x for x in y["cards"] if x["title"].lower() == "filesystems"][0]
    P.ok(y["scrolls"] and files["h"] <= 0.42 * y["page"] and files["y"] + files["h"] <= y["page"], "Storage with five drives: they scroll, and the file systems keep their place under them", y)
    said = rows["two"]["all"]
    level(P, rows["more-GPU"], "two graphics cards: their graphs start and end level", True)
    P.ok(said.count("asleep") == 1 and "powered down, no work" in said and "no reading while it sleeps" in said, "a graphics card that sleeps says so once, and its graph does not say it is gathering", said)
    said, top = rows["hot"]["all"], rows["more-Overview"]["scale"]
    P.ok(any("100%" in t for t in top) and not any(x.endswith("%") and float(x[:-1]) > 100 for t in top for x in t if x[:-1].replace(".", "").isdigit()), "at 97 % the scale of the large graph ends at 100 %", top)
    P.ok(any(x.endswith("over the limit") for x in said) and "all clear" not in said, "readings over their limits: the Overview says how many, and not that all is clear", [x for x in said if "limit" in x or "clear" in x])
    bad = {k: [rows[k][w] for w in ("out", "over")] for k in rows if k.startswith(("more-", "mains-")) and (rows[k]["out"] or rows[k]["over"])}
    P.ok(not bad, "and with all of these nothing runs over an edge or stands on another", bad)


def hard(tag):
    """The same window with more than it can hold: five drives, a second graphics card that sleeps, everything over its limit."""
    out = []
    for t, k in (("Storage", "many"), ("GPU", "two"), ("Overview", "hot")):
        out += [(20, 'app.tab = "%s"; app.ingest(root.sets.%s); app.ingest(root.sets.%s);' % (t, k, k)), (250, 'root.page("%s-hard-%s"); root.lists("%s-lists-%s");' % (tag, t, tag, t))]
    return out


def read_hard(P, rows, tag):
    r = {k: v for k, v in rows.items() if k.startswith(tag + "-hard-")}
    bad = {k: [v[w] for w in ("cut", "out", "over")] for k, v in r.items() if [x for x in v["cut"] if not any(o in x for o in OUTSIDE)] or v["out"] or v["over"]}
    P.ok(len(r) == 3 and not bad, "%s: with five drives, two graphics cards and every reading over its limit, too, all is whole and in its place" % tag, bad)
    lv = r[tag + "-hard-Overview"]["levels"]
    P.ok([lv.get("processor", lv.get("cpu")), lv["memory"], lv.get("storage", 1), lv["thermal"]] == [2, 1, 1, 2], "%s: a card's line is as serious as the alert is: the processor and the heat red, memory and the drive amber" % tag, lv)
    ls = [x for k, v in rows.items() if k.startswith(tag + "-lists-") for x in v["lists"]]
    P.ok(len(ls) >= 2 and all(x["mark"] and (not x["longer"] or x["gap"] == 2) for x in ls), "%s: a list longer than its card runs on to the card's line, and has the scroll mark" % tag, ls)


def part_small(P, tag="small", w=940, h=620, more=""):
    rows = look(P, tag, size(w, h) + tabs(tag, TABS + MORE) + hard(tag), dict(one=machine(), many=many(), two=two(), hot=hot()),
                [tag + "-" + t for t in TABS + MORE] + [tag + "-lists-Overview"], more)
    if rows:
        read_pages(P, {k: v for k, v in rows.items() if "-hard-" not in k and "-lists-" not in k}, tag)
        read_hard(P, rows, tag)


BIG = ',"high_contrast":true,"font_scale":1.25'


def part_large(P):
    part_small(P, "large", 1280, 800, BIG)


def part_both(P):
    part_small(P, "both", 940, 620, BIG)


def part_bare(P):
    says = {"Storage": ["—"], "Network": ["No network interface found.", "No connection of this kind right now."], "GPU": ["unavailable — no readable GPU utilisation counter"], "Thermal": ["no sensor is readable here"],
            "Power": ["No readable power draw: the CPU energy counter is root-only."], "Services": ["The services could not be read.", "systemctl show failed"],
            "Startup": ["No app starts when you sign in.", "The desktop session starts nothing of its own.", "The services could not be read."], "Overview": []}
    steps = size(1280, 800) + [(20, 'app.svc = { ok: false, available: false, rows: [], reason: "systemctl show failed" }; app.startupApps = { ok: true, rows: [] }; app.session = { ok: true, rows: [] }; app.connData = { ok: true, rows: [], byPid: {}, total: 0 };')]
    for t in says:
        steps += [(20, 'app.tab = "%s";' % t), (200, 'root.page("bare-%s"); root.words("said-%s");' % (t, t))]
    rows = look(P, "bare", steps, dict(one=bare()), ["said-" + t for t in says])
    if not rows:
        return
    for t, ws in says.items():
        got = rows["said-" + t]["all"]
        P.ok(all(x in got for x in ws), "%s with nothing to read says so: %s" % (t, ", ".join(ws) or "it still opens"), [x for x in got if len(x) > 14][:14])
    cards = rows["bare-Overview"]["cards"]
    P.ok("gpu" not in cards and "memory" in cards, "a machine with no graphics card has no card for one on its Overview", cards[:40])
    none = rows["bare-Thermal"]["cards"] + rows["bare-Power"]["cards"]
    P.ok("fans" not in none and "battery" not in none and "temperatures" in none and "power draw" in none, "and none for fans or a battery it does not have", none)
    bad = {k: [rows[k][w] for w in ("cut", "out", "over")] for k in rows if k.startswith("bare-") and (rows[k]["cut"] or rows[k]["out"] or rows[k]["over"])}
    P.ok(not bad, "every sentence is whole and in its place", bad)


ALL = {"text": part_text, "plain": part_plain, "small": part_small, "large": part_large, "both": part_both, "bare": part_bare}


def main():
    work, bad = pathlib.Path(tempfile.mkdtemp(prefix="t218p-")), 0
    try:
        B.TREE["qs"] = B.real("qs")
        if B.TREE["qs"]:
            B.TREE["dir"] = work / "tree"
            shutil.copytree(QS, B.TREE["dir"], ignore=shutil.ignore_patterns("__pycache__", "*.bak*", ".git", "archive", "tests"))
            B.HEAD = B.HEAD.replace('import QtQuick\n', 'import QtQuick\nimport QtTest\n', 1)
        for name, fn in ALL.items():
            if ONLY and name not in ONLY:
                continue
            P = B.Part(name, name)
            if name != "text" and not B.TREE["qs"]:
                P.skip("Quickshell is not installed: the pages were read but not measured")
            else:
                try:
                    fn(P)
                except Exception:
                    P.ok(False, "the part ran to its end", traceback.format_exc())
            print("== " + name + "\n" + "\n".join(P.rows), flush=True)
            bad += P.bad
    finally:
        shutil.rmtree(work, ignore_errors=True)
    print("\ntest_t0218_pages: %s (%d failed)" % ("PASS" if not bad else "FAIL", bad))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
