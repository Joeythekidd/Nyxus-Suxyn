#!/usr/bin/env python3
"""T-0218: System Monitor's Overview opens on ONE large reading, and every card on it carries a live one.

The owner chose this page from its drawing on 2026-12-24 and asked for more inside every card: more graphs and live
readings, and no empty lower half. What this pins, on the files themselves:

  1. the page's shape: with room, the processor as one large reading and four cards beside it, the busiest programs
     as a list beside what moves through, then heat, alerts and the system; in a small window the page it was
  2. nothing the page showed is lost: the Activity graph's three readings are the graphs of the large reading and of
     the memory and graphics cards
  3. the large reading is a button, reads only what the window already keeps (no clock, no process of its own), holds
     its place as its figure changes, and takes every colour from the theme
  4. the heat and alert rows are the system's meter with a mark at the limit, read from the alert rules' own limits,
     and the three lists of the last row are only kept while they are seen
  5. a card that leads somewhere is a button for the keyboard and a screen reader, not for the pointer only
  6. the graphs: readings that stand apart are joined by a curve that goes through every one of them and never beyond
     the two it joins, and the newest one is marked; the CPU page's threads stand in full rows
  7. the four new phrases are in Spanish and French

Run: PYTHONDONTWRITEBYTECODE=1 python3 tests/test_t0218_overview.py     (exit 0 = PASS)
"""
import pathlib, re, shutil, subprocess, sys

repo = pathlib.Path(__file__).resolve().parent.parent
qs = repo / "quickshell"
bad = 0
def ok(cond, msg):
    global bad
    print(("PASS " if cond else "FAIL ") + msg)
    if not cond: bad += 1
def read(p): return (qs / p).read_text(encoding="utf-8")
def code(text): return re.sub(r"//[^\n]*", "", text)
def block(text, start, end):
    i = text.find(start)
    j = text.find(end, i + len(start)) if i >= 0 else -1
    return text[i:j] if i >= 0 and j > i else ""

over, lead, tile, pill, win, reading, gauge = (code(read(p)) for p in (
    "sysmon/SmOverview.qml", "sysmon/SmLead.qml", "sysmon/SmTile.qml", "sysmon/SmHeatPill.qml", "Sysmon.qml", "sysmon/SmReading.qml", "sysmon/SmGauge.qml"))

# ---------------------------------------------------------------- 1. the page's shape
ok("readonly property bool roomy: smRoot.height >= 620 && smRoot.width >= 860" in over, "one switch says whether the window has room")
ok(re.search(r"RowLayout \{\s+visible: smRoot\.roomy\s+Layout\.fillWidth: true\s+Layout\.fillHeight: true\s+Layout\.preferredHeight: 30\s+spacing: Theme\.s3\s+SmLead \{", over) is not None,
   "with room the page opens on the large reading, in the tallest row")
ok(re.search(r"RowLayout \{\s+visible: !smRoot\.roomy\s+Layout\.fillWidth: true\s+spacing: Theme\.s3\s+SmTile \{ win: smRoot\.win;\s+kicker: qsTr\(\"CPU\"\)", over) is not None,
   "a small window keeps its row of cards (the window's richer ones stand in it)")
big = re.findall(r"SmTile \{ (?:id: \w+; )?win: smRoot\.win; big: true\s[^{}]*?kicker: qsTr\(\"(\w+)\"\)", over)
ok(big == ["Memory", "GPU", "Storage", "Network"], "four cards stand beside it: memory, graphics, storage, network (%s)" % big)
cards = block(over, "SmLead {", 'kicker: qsTr("CPU")')          # from the large reading to the small window's first card
ok(all(cards.count('tid: "%s"' % t) == 1 for t in ("Memory", "GPU", "Storage", "Network")), "each of the four opens its own page")
ok(cards.count("series: [") == 4 and all(('key: "%s"' % k) in cards for k in ("mem", "gpu", "dr", "dw", "rx", "tx")),
   "each of the four carries its own reading over time")
ok("visible: smRoot.win.hasGpu || !smRoot.win.everLoaded" in cards and "Layout.columnSpan: gfx.visible ? 1 : 2" in cards,
   "a machine with no graphics card to read has no card for one: memory takes its place")
ok("parts: smRoot.memWork" in cards and cards.count("meter: ") >= 2, "memory shows what holds it, graphics and storage what fills")
ok(re.search(r"id: lead\s+visible: smRoot\.roomy\s+Layout\.fillWidth: true\s+Layout\.fillHeight: true\s+Layout\.preferredWidth: 11", over) is not None
   and "ColumnLayout {\n                    anchors.fill: parent\n                    spacing: 1\n                    Repeater {" in over,
   "the busiest programs are a list, as wide as the large reading above it")
ok(re.search(r"SmPanel \{\s+id: heatPanel\s+visible: smRoot\.roomy", over) is not None and "id: tcPanel\n            visible: !smRoot.roomy" in over,
   "the last row: the heat of each part with room, Top consumers in a small window")

# ---------------------------------------------------------------- 2. nothing is lost
ok(re.search(r"SmPanel \{\s+visible: !smRoot\.roomy\s+Layout\.fillHeight: true\s+Layout\.preferredWidth: 3\s+id: actPanel\s+title: qsTr\(\"ACTIVITY\"\)", over) is not None,
   "the Activity graph stays for the small window")
ok('series: [{ key: "cpu", color: ld.win.cTeal, label: qsTr("CPU") }]' in lead and 'key: "mem"' in cards and 'key: "gpu"' in cards,
   "its three readings are drawn with room too: the processor in the large reading, memory and graphics on their cards")
ok(re.search(r'Accessible\.name: [^\n]*\n\s+: qsTr\("No alerts this session\. System Monitor watches CPU above', over) is not None
   and "visible: smRoot.roomy || smRoot.win.alertLog.length === 0" in over,
   "what is watched stands as readings in the small window too, and a screen reader is told it in the sentence that stood there")
ok(over.count('SmInfoLine { label: qsTr("Up for")') == 1 and 'label: qsTr("Kernel")' in over and 'label: qsTr("Swap")' in over,
   "the facts of the system are all still there")

# ---------------------------------------------------------------- 3. the large reading
ok(all(s in lead for s in ("activeFocusOnTab: true", "Accessible.role: Accessible.Button", "Qt.Key_Return", "Qt.Key_Space",
                           'ld.win.tab = "CPU"', "FocusRing { anchors.fill: parent; active: ld.activeFocus")),
   "the large reading is a button: the pointer, Enter and Space open the CPU page")
ok(all(not re.search(r"\b(Timer|Process|FileView|XMLHttpRequest)\b", t) for t in (lead, pill)) and "Timer {" not in over,
   "nothing on the page has a clock or reads anything of its own: every figure is one the window keeps")
ok("SmReading {" in lead and "TextMetrics { id: widest; font: fig.font; text: rd.room }" in reading and 'property string room: "100"' in reading
   and "- Math.round(digit.tightBoundingRect.x)" in reading,
   "the figure keeps its place: what stands beside it does not move from 9 to 100, nor the figure from 19 to 20")
ok("Flow {" not in lead and lead.count("<= head.sideWidth") == 2, "the key under the bar stays on one line: a name with no room steps aside")
ok("visible: ld.win.perCore && ld.win.cores.length > 0" in lead and "model: strip.cell >= 2 ? strip.n : 0" in lead,
   "one bar for each thread, when the window keeps them and each can have two pixels")
ok("readonly property bool filled: hp.win.heat > (Theme.mxBleed ? 1 : 0)" in pill and "opacity: hp.filled ? 1 : 0" in pill
   and 'MbDot { visible: !hp.filled; tone: hp.win.heat === 1 ? "hot" : "live"' in pill,
   "WARM is an amber dot and a white word, as every warning is; only HOT is a filled tag")
hexes = [n for n, t in (("SmLead", lead), ("SmHeatPill", pill), ("SmOverview", over)) if re.search(r'"#[0-9A-Fa-f]{3,8}"', t)]
ok(hexes == [], "every colour comes from the theme (%s)" % hexes)

# ---------------------------------------------------------------- 4. rows against their limits
ok(over.count("SmGauge {") == 2 and "MbBar {" in gauge and "trackH: 4; meter: true" in gauge and "full: gg.level === 2" in gauge,
   "a reading against its limit is the system's one meter, wine into copper, and ends in the danger colour at the limit")
ok("visible: gg.limit >= 0 && gg.limit <= 1" in gauge and "x: Math.round((parent.width - 1) * gg.limit)" in gauge, "a mark stands where the limit is")
watch = block(over, "readonly property var watchRows: {", "    readonly property var alertSpans")
ok(all(s in watch for s in ("w.cpuAlert", "w.memAlert", "w.diskAlert", "w.tempAlert", "w.swapAlert")),
   "the alert card reads the rules' own limits")
ok("readonly property bool shown: smRoot.visible && smRoot.roomy" in over and over.count("if (!smRoot.shown) return [];") == 2 and "if (!smRoot.visible) return [];" in watch,
   "the three lists of the last row are only kept while they are seen (what the alerts watch, in the small window too)")
ok('kind: "start", key: c.key' in win and 'kind: "clear", key: ks[i]' in win, "the alert log names the rule, so a start finds its own end in the last hour")
ok("smRoot.sparkNote(out, smRoot.leadKind !== w.topKind);" in over and "if (!fresh && w.histRev === smRoot.sparkAt) return;" in over,
   "a row's small graph takes one reading for each of the window's samples, never by a clock")

# ---------------------------------------------------------------- 5. a card is a button
ok(all(s in tile for s in ("activeFocusOnTab: tl.tid.length > 0", "Accessible.role: tl.tid.length > 0 ? Accessible.Button : Accessible.StaticText",
                           "Accessible.onPressAction: if (tl.tid.length) tl.win.tab = tl.tid", "Qt.Key_Space",
                           "FocusRing { anchors.fill: parent; active: tl.activeFocus")),
   "a card that leads somewhere is a button for the keyboard and a screen reader, and shows where the keyboard is")
ok("readonly property bool hot: tlHov.hovered || tl.activeFocus" in tile, "its line lifts for the keyboard as it does for the pointer")

# ---------------------------------------------------------------- 6. the graphs
raw, cpu = read("sysmon/SmChart.qml"), read("sysmon/SmCpu.qml")
chart = code(raw)
ok("else sg = ch.joined(sg);" in chart and "Math.max(0, Math.min(1, v / ymax))" in chart, "a stretch of readings is joined by the curve, inside the graph's own bounds")
ok("if (s === 0 && i === n - 1) out.end = Qt.point(x, y);" in chart and re.search(r"id: nowDot\s+readonly property var at: ch\.g && !ch\.win\.paused \? ch\.g\.end : null", chart) is not None,
   "the newest reading of the solid line is marked, and only while the readings run")
joined = block(raw, "    function joined(p) {", "\n    }\n") + "\n    }"          # that one function, whatever stands after it
grid = re.search(r"columns: \{\n(.*?)\n            \}", code(cpu), re.S)
ok("return" in joined and "columnSpacing: Theme.s6" in code(cpu) and grid is not None, "the curve and the thread grid's rule are found")
node = shutil.which("node")
if node and joined and grid:
    js = "const Qt = { point: (x, y) => ({ x, y }) }; const joined = eval('(' + %r + ')');\n" % joined.strip()
    js += "function cols(n, w) { const smRoot = { win: { cores: Array(n) } }, coreGrid = { width: w, columnSpacing: 16 }, Theme = { tMicro: 10 };\n%s }\n" % grid.group(1)
    js += """
let seed = 7; const rnd = () => (seed = (seed * 48271) % 2147483647) / 2147483647;
let lost = 0, over = 0;
for (let r = 0; r < 600; r++) {
  const k = 3 + Math.floor(rnd() * 40), step = 3 + rnd() * 40, p = []; let x = 0;
  for (let i = 0; i < k; i++) { p.push({ x, y: i && rnd() < 0.2 ? p[i - 1].y : rnd() * 100 }); x += step * (0.5 + rnd()); }
  const o = joined(p); let at = 0;
  for (const q of p) if (!o.some(z => Math.abs(z.x - q.x) < 1e-6 && Math.abs(z.y - q.y) < 1e-6)) lost++;
  for (const z of o) { while (at < k - 2 && z.x > p[at + 1].x + 1e-9) at++;
    if (!(z.y >= Math.min(p[at].y, p[at + 1].y) - 1e-6 && z.y <= Math.max(p[at].y, p[at + 1].y) + 1e-6)) over++; }
}
const dense = Array.from({ length: 400 }, (_, i) => ({ x: i * 1.5, y: i % 9 }));
console.log([lost, over, joined(dense) === dense, [4, 8, 12, 16, 24, 32].every(n => n % cols(n, 1026) === 0), cols(16, 1026), cols(16, 686)].join(" "));
"""
    got = subprocess.run([node, "-e", js], capture_output=True, text=True, timeout=60)
    ok(got.returncode == 0 and got.stdout.split() == ["0", "0", "true", "true", "8", "4"],
       "run on 600 made-up graphs: every reading is on the curve, none is passed, dense history is left straight; 16 threads stand 8 + 8, and 4 x 4 in a small window (%s)" % (got.stdout.strip() or got.stderr.strip()[-200:]))
else:
    print("note: no node here, the curve and the grid were read but not run")

# ---------------------------------------------------------------- 7. the new phrases
new = ("Peak", "busiest %1 at %2", "1 connection", "%1 connections")
for lang in ("es", "fr"):
    rows = dict(l.rstrip("\n").split("\t", 1) for l in (qs / "i18n" / (lang + ".tsv")).read_text(encoding="utf-8").splitlines() if "\t" in l)
    ok(all(rows.get(w, "").strip() and rows[w] != w for w in new), "%s has the four new phrases" % lang)
pot = (qs / "i18n" / "nyxus-shell.pot").read_text(encoding="utf-8")
ok(all(('msgid "%s"' % w) in pot for w in new), "the catalogue has them")

print("test_t0218_overview: %s" % ("PASS" if bad == 0 else "%d FAILED" % bad))
sys.exit(1 if bad else 0)
