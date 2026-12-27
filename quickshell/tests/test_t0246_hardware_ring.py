#!/usr/bin/env python3
"""T-0246: Hardware colours a figure by one rule, "white until the limit".

    python3 tests/test_t0246_hardware_ring.py [the quickshell folder]

  heat   white below the limit set in Settings (85 °C as delivered), amber at it, red from 10 °C over it
  fill   a memory or a volume: white below 90 %, amber from 90, red from 95
  load   never colours: a processor or a card without a sensor at 100 % stays white

1. The window's own code, cut out of Hardware.qml and run under node: the rule at every step, what each of the four cards
   hands it, a graphics card with and without a sensor, a sensor beside its chip's own limit, and Health's sentences.
2. The rule planted back as it was (amber from 80 % of the limit, load counted) turns the rows red.
3. No page of the app keeps a limit of its own beside it.
4. Which drive a volume lies on: the kernel's links, read from a made-up sysfs, and what the Storage page makes of them.
5. The light page paints the colours the light tool sends.
6. A built-in graphics chip is never drawn with memory of its own, a drive's temperature is its Composite, and the signal
   graph gives back the dBm that was read.
"""
import importlib.util, json, os, pathlib, re, shutil, subprocess, sys, tempfile
from pathlib import Path

sys.dont_write_bytecode = True
ARGS = [a for a in sys.argv[1:] if not a.startswith("-")]
QS = pathlib.Path(ARGS[0] if ARGS else pathlib.Path(__file__).resolve().parents[1]).resolve()
SRC = (QS / "Hardware.qml").read_text(encoding="utf-8")
W, A, R = "white", "amber", "red"
rows = []


def ok(good, what, why=""):
    rows.append(bool(good))
    print(("ok    " if good else "FAIL  ") + what + ("" if good or not why else ": " + str(why)[:500]))
    return bool(good)


def block(pattern, src=SRC):
    """The { } that opens after `pattern`: its strings and its comments do not count as braces."""
    m = re.search(pattern, src)
    if not m:
        return ""
    a = src.index("{", m.end() - 1)
    deep = 0
    for t in re.finditer(r'"(?:\\.|[^"\\\n])*"|//[^\n]*|/\*.*?\*/|(?<=[(,=:])\s*/(?:\\.|[^/\\\n])+/|[{}]', src[a:], re.S):
        if t.group() == "{":
            deep += 1
        elif t.group() == "}":
            deep -= 1
            if deep == 0:
                return src[a:a + t.end()]
    return ""


def func(name):
    m = re.search(r"\bfunction %s\s*\(([^)]*)\)" % name, SRC)
    return "win.%s = function (%s) %s;" % (name, m.group(1), block(r"\bfunction %s\s*\([^)]*\)" % name)) if m else ""


FUNCS = ("hasValue", "postureOf", "stepOf", "toneOf", "gpuPosture", "sensStep", "sensWarn")
CARDS = {i: re.search(r"\bposture:\s*(win\.[^\n]+)", SRC[max(0, SRC.find("id: %s\n" % i)):]) for i in ("vitCpu", "vitMem", "vitDisk")}          # the first one after the card's own id


def harness(rule=None):
    js = ["const Theme = { swaDangerMi: 'red', swaWarnMi: 'amber', swaOkMi: 'white', swaText: 'white' };",
          "String.prototype.arg = function (v) { return this.replace(/%\\d/, v); }; function qsTr(t) { return t; }",
          "const win = { warnTemp: 85, noLimit: '', missing: [], problems: 0, gpuRows: [], gpus: [], kern: {}, batt: {}, inv: {}, sensorName: n => n, toDisplay: c => c, degSuffix: () => '°C' };"]
    js += [func(n) for n in FUNCS]
    if rule:
        js.append("win.postureOf = %s;" % rule)
    js.append("const out = {};")
    js.append("out.heat = {}; for (const c of [20, 84, 84.9, 85, 94, 94.9, 95, 110]) out.heat[c] = [win.postureOf('heat', c), win.toneOf('heat', c)];")
    js.append("out.fill = {}; for (const p of [0, 80, 89, 89.9, 90, 94, 94.9, 95, 100]) out.fill[p] = [win.postureOf('fill', p), win.toneOf('fill', p)];")
    js.append("out.unread = [null, undefined, '', NaN].map(v => [win.postureOf('heat', v), win.postureOf('fill', v)]).flat();")
    js.append("win.warnTemp = 70; out.moved = [69, 70, 79, 80].map(c => win.postureOf('heat', c)); win.warnTemp = 85;")
    js.append("out.gpu = {}; for (const t of [84, 85, 94, 95]) out.gpu[t] = win.gpuPosture({ temp: t, util: 100 });")
    js.append("out.gpu.none = win.gpuPosture({ temp: -1, util: 100 }); out.gpu.absent = win.gpuPosture(null);")
    js.append("const cpu = () => %s, mem = () => %s, disk = () => %s;" % tuple(CARDS[i].group(1) if CARDS[i] else "'missing'" for i in ("vitCpu", "vitMem", "vitDisk")))
    js.append("win.cpu = { pct: 100 }; out.cpu = {}; for (const t of [84, 85, 94, 95]) { win.cpuTemp = { c: t }; out.cpu[t] = cpu(); } win.cpuTemp = null; out.cpu.none = cpu();")
    js.append("out.mem = {}; out.disk = {}; for (const p of [89, 90, 94, 95]) { win.mem = { pct: p }; win.rootMount = { pct: p }; out.mem[p] = mem(); out.disk[p] = disk(); } win.mem = {}; win.rootMount = null; out.mem.none = mem(); out.disk.none = disk();")
    js.append("out.sens = [[84, null], [85, null], [95, null], [79, 84.9], [80, 84.9], [84.9, 84.9]].map(x => win.sensStep({ kind: 'temp', value: x[0], crit: x[1] }));")
    js.append("const notices = () => %s;" % block(r"readonly property var notices\s*:"))
    hot = re.search(r"readonly property bool hotWarn:\s*([^\n]+)", SRC)
    js.append("out.said = {}; win.hot = null; win.hotWarn = false; for (const p of [79, 80, 89, 90, 94, 95]) { win.inv = { storage: { mounts: [{ target: '/', pct: p }], disks: [] } }; out.said[p] = notices().map(n => [n.level, n.text]); } win.inv = {};")
    js.append("out.warm = {}; for (const t of [84, 85, 94, 95]) { win.hot = { c: t, name: 'k10temp/Tctl' }; win.hotWarn = %s; out.warm[t] = notices().map(n => n.level); }" % (hot.group(1) if hot else "false"))
    # a graphics card that is hot by itself, beside a cool processor; and the card whose own sensor is the hottest of all
    js.append("out.card = {}; win.hot = { c: 60, name: 'k10temp/Tctl' }; win.hotWarn = false; win.gpus = [{ slot: '1', driver: 'nvidia' }, { slot: '2', driver: 'amdgpu' }];")
    js.append("const rows = (a, b) => [{ slot: '1', name: 'RTX 5050 Laptop', temp: a }, { slot: '2', name: 'Radeon 780M', temp: b }]; const line = () => notices().map(n => [n.level, n.step, n.who, n.heat, n.go, !!n.card]);")
    js.append("for (const t of [84, 85, 94, 95, 97]) { win.gpuRows = rows(t, 50); out.card[t] = line(); } win.gpuRows = rows(-1, -1); out.card.asleep = line();")
    js.append("win.gpuRows = rows(97, 50); win.hot = { c: 87, name: 'k10temp/Tctl' }; win.hotWarn = true; out.card.both = line();")
    js.append("win.gpuRows = rows(50, 90); win.hot = { c: 90, name: 'amdgpu/edge' }; out.card.own = line(); win.hot = { c: 96, name: 'amdgpu/junction' }; out.card.inner = line();")
    js.append("console.log(JSON.stringify(out));")
    return "\n".join(js)


def run(rule=None):
    r = subprocess.run([shutil.which("node"), "-e", harness(rule)], capture_output=True, text=True, timeout=60)
    return (json.loads(r.stdout), "") if r.returncode == 0 else (None, (r.stdout + r.stderr)[-600:])


def judge(o):
    """[(what, good, seen)]: every step the rule promises."""
    out = []
    for c, want in ((84, W), (85, A), (94, A), (95, R)):
        k = str(c)
        out.append(("%d °C is %s: the rule, a figure on a page, the processor's ring, a graphics card's" % (c, want),
                    o["heat"][k] == [want, want] and o["cpu"][k] == want and o["gpu"][k] == want, [o["heat"][k], o["cpu"][k], o["gpu"][k]]))
    for p, want in ((89, W), (90, A), (94, A), (95, R)):
        k = str(p)
        out.append(("%d %% full is %s: the rule, a figure on a page, the memory's ring, the storage's" % (p, want),
                    o["fill"][k] == [want, want] and o["mem"][k] == want and o["disk"][k] == want, [o["fill"][k], o["mem"][k], o["disk"][k]]))
    out.append(("just under a step is still the step below (84.9, 94.9 °C; 89.9, 94.9 %)",
                [o["heat"]["84.9"][0], o["heat"]["94.9"][0], o["fill"]["89.9"][0], o["fill"]["94.9"][0]] == [W, A, W, A], o["heat"]))
    out.append(("no sensor at 100 % load stays white, on the processor and on a graphics card", o["cpu"]["none"] == W and o["gpu"]["none"] == W, [o["cpu"]["none"], o["gpu"]["none"]]))
    out.append(("a reading that was not given is no fault", set(o["unread"]) == {W} and {o["mem"]["none"], o["disk"]["none"], o["gpu"]["absent"]} == {W}, o["unread"]))
    out.append(("the limit is the one set in Settings: at 70 °C the steps are 70 and 80", o["moved"] == [W, A, A, R], o["moved"]))
    out.append(("a sensor follows the rule, and its chip's own critical limit where that is lower", o["sens"] == [0, 1, 2, 0, 1, 2], o["sens"]))
    out.append(("Health says a volume is nearly full from 90 %, not from 80 %", all(o["said"][k] == [] for k in ("79", "80", "89")), o["said"]))
    out.append(("Health's sentence is amber from 90 % and red from 95 %", [[x[0] for x in o["said"][k]] for k in ("90", "94", "95")] == [[1], [1], [2]], o["said"]))
    out.append(("Health's heat sentence goes by the same steps", [o["warm"][k] for k in ("84", "85", "94", "95")] == [[], [1], [1], [2]], o["warm"]))
    c = o["card"]
    out.append(("97 °C on a card alone, the processor cool: Health names the card, in red, and leads to Graphics", c["97"] == [[2, 2, "RTX 5050 Laptop", 97, "Graphics", True]], c["97"]))
    out.append(("Health's line for a card goes by the ring's steps", [[x[0] for x in c[k]] for k in ("84", "85", "94", "95", "asleep")] == [[], [1], [1], [2], []], c))
    out.append(("a hot processor and a hot card are two lines", [[x[0], x[2]] for x in c["both"]] == [[1, "k10temp/Tctl"], [2, "RTX 5050 Laptop"]], c["both"]))
    out.append(("a card whose own sensor is the hottest is said once; a hotter sensor inside it is not kept back",
                [x[2] for x in c["own"]] == ["Radeon 780M"] and [x[2] for x in c["inner"]] == ["amdgpu/junction", "Radeon 780M"], [c["own"], c["inner"]]))
    return out


if not ok(shutil.which("node"), "node is on this machine (the window's own functions are run)"):
    sys.exit(1)
got, err = run()
if ok(got is not None, "the rule, the cards and Health run on the rows", err):
    for what, good, seen in judge(got):
        ok(good, what, seen)
    # the rule as it was: amber from 80 % of the limit, red at it
    old, err = run("function (kind, v, asStep) { var f = Number(v) / (kind === 'heat' ? win.warnTemp : 90); var at = f >= 1 ? 2 : f >= 0.8 ? 1 : 0; return asStep ? at : ['white', 'amber', 'red'][at]; }")
    ok(old is not None and sum(1 for _w, good, _s in judge(old) if not good) >= 8, "the rows catch the old rule planted back", err)

# 3. nobody keeps a second limit
own = []
for f in [QS / "Hardware.qml"] + sorted((QS / "hardware").glob("Hw*.qml")):
    for n, line in enumerate(f.read_text(encoding="utf-8").splitlines(), 1):
        code = re.sub(r"//.*$", "", line)
        if re.search(r">=?\s*(?:w|win|hw\.win)\.warnTemp\b", code) or re.search(r"\b(?:mem|swap|root|rootMount|modelData|cpu)\.pct\)?\s*>=?\s*\d\d", code):
            own.append("%s:%d" % (f.name, n))
ok(not own, "no page keeps a limit of its own for a heat, a memory, a volume or the load", own)

# 4. a drive's Used and Free and the list of volumes under it tell of the same volumes. Which drive a volume lies on is the
# kernel's own answer, read here from a made-up sysfs: a folder of links like the real one, handed to the reader.
spec = importlib.util.spec_from_file_location("hardware_io", QS / "hardware-io.py")
io = importlib.util.module_from_spec(spec)
spec.loader.exec_module(io)
with tempfile.TemporaryDirectory(prefix="t0246-", dir=os.environ.get("NYX_TEST_TMP") or None) as d:
    sysfs, dev = Path(d) / "sys", Path(d) / "dev"
    (sysfs / "class/block").mkdir(parents=True)
    (dev / "mapper").mkdir(parents=True)

    def node(name, parent=None, over=()):
        """one block device: a drive, a partition of `parent`, or a mapped one that lies over others"""
        at = sysfs / "devices" / (parent or "") / name
        at.mkdir(parents=True)
        (dev / name).touch()
        (sysfs / "class/block" / name).symlink_to(at)
        if parent:
            (at / "partition").write_text("1\n")
        else:
            (at / "slaves").mkdir()
            for o in over:
                (at / "slaves" / o).symlink_to(sysfs / "class/block" / o)
            if not over:
                (at / "device").mkdir()

    def mapped(name, dm):
        (dev / "mapper" / name).symlink_to("../" + dm)
        return dev / "mapper" / name

    node("nvme0n1"); node("nvme0n1p1", "nvme0n1"); node("sdb"); node("sdb1", "sdb"); node("sdb2", "sdb"); node("sdc"); node("sdc1", "sdc")
    node("dm-0", over=["sdb2"])
    node("dm-1", over=["dm-0"])
    node("dm-2", over=["sdb2", "sdc1"])
    node("dm-3", over=["sdb2"]); (sysfs / "class/block/dm-3/slaves/gone1").symlink_to(sysfs / "class/block/gone1")
    node("dm-4", over=["dm-5"]); node("dm-5", over=["dm-4"])          # a ring of links must come to an end
    (sysfs / "fs/btrfs/0000/devices").mkdir(parents=True)
    for n in ("nvme0n1p1", "sdc1"):
        (sysfs / "fs/btrfs/0000/devices" / n).symlink_to(sysfs / "class/block" / n)
    under = lambda src, fs="ext4": io._disks_under(str(src), fs, sysfs)
    for what, seen, want in [
        ("a plain partition lies on its drive", under(dev / "sdb1"), ["sdb"]),
        ("a volume on a whole drive lies on that drive", under(dev / "sdb"), ["sdb"]),
        ("a mapped partition (encryption) lies on the drive under it", under(mapped("one", "dm-0")), ["sdb"]),
        ("mapped on mapped (a volume group in an encrypted partition) is followed down to the drive", under(mapped("two", "dm-1")), ["sdb"]),
        ("one volume over two drives names both", under(mapped("three", "dm-2")), ["sdb", "sdc"]),
        ("a btrfs over two devices names both drives, whichever of them is mounted", under(dev / "nvme0n1p1", "btrfs"), ["nvme0n1", "sdc"]),
        ("a btrfs the kernel lists nowhere, a name that is no device, a ring of links and a half-read volume name none",
         [under(dev / "sdb1", "btrfs"), under(dev / "mapper/none"), under("tmpfs"), under(mapped("ring", "dm-4")), under(mapped("half", "dm-3"))], [[]] * 5),
    ]:
        ok(seen == want, what, seen)
body = re.search(r"def _disks_under.*?(?=\ndef )", (QS / "hardware-io.py").read_text(encoding="utf-8"), re.S).group(0)
ok(not re.search(r"_run\(|subprocess|lsblk|smartctl|open\(", body), "the reader starts no program and opens no device")

STORE = (QS / "hardware" / "HwStorage.qml").read_text(encoding="utf-8")
JOIN = block(r"readonly property var lying\s*:", STORE)
TWO = [{"name": "nvme0n1"}, {"name": "sdb"}]
CASES = [
    ("the page puts a volume on the one drive it lies on", [{"src": "a", "disks": ["nvme0n1"]}, {"src": "b", "disks": ["sdb"]}, {"src": "c", "disks": ["sdb"]}],
     {"nvme0n1": [["a"], []], "sdb": [["b", "c"], []]}),
    ("a volume over two drives is on neither, and each names the other", [{"src": "a", "disks": ["nvme0n1", "sdb"]}], {"nvme0n1": [[], ["sdb"]], "sdb": [[], ["nvme0n1"]]}),
    ("an empty answer, an old one without the field and a drive that is not listed claim nothing", [{"src": "/dev/sdb1", "disks": []}, {"src": "/dev/sdb2"}, {"src": "x", "disks": ["sdz"]}],
     {"nvme0n1": [[], []], "sdb": [[], []]}),
]
js = "const put = hw => { %s }; console.log(JSON.stringify(%s.map(c => { const o = put({ disks: %s, mounts: c[1] }), r = {}; for (const k in o) r[k] = [o[k].on.map(m => m.src), o[k].also]; return r; })));" % (JOIN[1:-1], json.dumps([list(c) for c in CASES]), json.dumps(TWO))
r = subprocess.run([shutil.which("node"), "-e", js], capture_output=True, text=True, timeout=60)
if ok(JOIN and r.returncode == 0, "the page's own join of volumes and drives runs", r.stderr):
    for (what, _m, want), seen in zip(CASES, json.loads(r.stdout)):
        ok(seen == want, what, seen)

# 5. a colour of the light page is the colour the lamp is given
RGB = (QS / "hardware" / "HwRgb.qml").read_text(encoding="utf-8")
names = re.search(r'rgbNames:\s*(\[[^\]]*\])', SRC).group(1)
ok(json.loads(names) == list(io.RGB_PALETTE) and '"colors": RGB_PALETTE' in (QS / "hardware-io.py").read_text(encoding="utf-8"), "the light tool's answer brings the colour of every name the page offers")
ok("hw.win.rgb.colors" in RGB and "swatchColor" not in RGB + SRC and "visible: lamp.length > 0" in RGB, "a swatch is painted in the tool's colour, and in none where the tool names none")

# 6. what a page draws or says is what was read
NET = (QS / "hardware" / "HwNetwork.qml").read_text(encoding="utf-8")
keep = re.search(r'o\["dbm:" \+ win\.net\[i\]\.name\] = ([^;]+);', SRC)
back = re.search(r'key: "dbm:".*?fmt: function \(v\) \{([^}]*)\}', NET, re.S)
js = ["const win = { temps: [{ name: 'nvme/Sensor 2', c: 64.8 }, { name: 'k10temp/Tctl', c: 60 }, { name: 'nvme/Composite', c: 50.9 }], net: [{ name: 'w', wifi: { signal_dbm: 0 } }] }; const i = 0, out = {};"]
js += [func(n) for n in ("hasValue", "findTemp", "driveTemp", "gpuOwnMemory")]
js.append("out.drive = win.driveTemp && win.driveTemp().c; win.temps = [{ name: 'nvme/temp1_input', c: 41 }]; out.bare = win.driveTemp && win.driveTemp().c; win.temps = []; out.none = win.driveTemp && win.driveTemp();")
js.append("const own = (v, n, m) => win.gpuOwnMemory ? win.gpuOwnMemory({ vendor: v, name: n, mem_total: m }) : 'missing';")
js.append("out.built = [own('amd', 'Radeon 760M / 780M', 4e9), own('amd', 'HawkPoint1', 4e9), own('amd', 'Radeon Vega 8', 2e9), own('intel', 'Iris Xe Graphics', 1e9), own('nvidia', 'GeForce RTX 5060', null)];")
js.append("out.own = [own('nvidia', 'GeForce RTX 5060 Laptop GPU', 8e9), own('amd', 'Radeon RX 7600', 8e9), own('intel', 'Arc B580', 12e9)];")
js.append("out.dbm = [-20, -35, -50, -67, -92].map(d => { win.net[0].wifi.signal_dbm = d; const v = %s; return (function (v) { %s })(v); });" % (keep.group(1) if keep else "null", back.group(1) if back else "return ''"))
js.append("console.log(JSON.stringify(out));")
r = subprocess.run(["node", "-e", "\n".join(js)], capture_output=True, text=True, timeout=30)
o = json.loads(r.stdout) if r.returncode == 0 and r.stdout.strip() else {}
ok(o.get("drive") == 50.9 and o.get("bare") == 41 and o.get("none") is None and o, "a drive's temperature is its Composite, not its hottest chip", o or r.stderr)
ok(o.get("built") == [False] * 5, "a chip built into the processor is drawn without memory of its own", o.get("built"))
ok(o.get("own") == [True] * 3, "a card with memory of its own keeps it", o.get("own"))
ok(o.get("dbm") == ["-20 dBm", "-35 dBm", "-50 dBm", "-67 dBm", "-92 dBm"], "the signal graph says the dBm that was read, strong or weak", o.get("dbm"))
print("%d of %d passed" % (sum(rows), len(rows)))
sys.exit(0 if all(rows) else 1)
