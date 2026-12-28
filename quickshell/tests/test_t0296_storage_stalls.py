#!/usr/bin/env python3
"""T-0296: System Monitor says "Storage stalls" only while a drive is at work.

The kernel's waiting figure (/proc/pressure/io) also counts programs that merely sit on io_uring, an open terminal for one:
it stands at 90% with every drive asleep. The REAL window in a sealed room (t0265_room.py), in two parts:
A. The rule, with invented readings put through the window's own ingest(), two seconds apart on its own clock: idle and busy
   drives, both limits, the edges, readings that are missing, several drives, memory that only looks like a drive (zram),
   idle -> busy -> idle, and the hold time.
B. The whole way: the tree's own helper, with only the kernel's two sources invented, polled by the window: the warning on
   the screen comes with the drive's work and goes with it, and a drive that hangs (no byte moved) is warned of.
Run: python3 -B tests/test_t0296_storage_stalls.py [another quickshell tree]
"""
import json, pathlib, sys

HERE = pathlib.Path(__file__).resolve().parent
QS = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else HERE.parent).resolve()
sys.path.insert(0, str(HERE))
from t0265_room import REAL, Room  # noqa: E402

bad = 0


def ok(good, what, more=""):
    global bad
    bad += not good
    print("%-5s %s%s" % ("ok" if good else "FAIL", what, "" if good or more == "" else "   " + str(more)[:600]), flush=True)


# ---------------------------------------------------------------- A. the rule
# Each reading: [the kernel's figure, {drive: busy %}]. Before each one everything the window kept grows two seconds older,
# so the window's own clock (Date.now()) runs as in life. -> for each reading the stall warning, [words, how bad], or null.
WALK = """(function (rows, hold) {
    win.paused = true; win.hist = { t: [] }; win.alertSince = {}; win.alerts = []; win.alertLog = [];
    SettingsStore.setValue("app_mon_alert_hold", hold);
    const said = rows.map(function (r) {
        win.hist.t = win.hist.t.map(function (t) { return t - 2000; });
        for (const k of Object.keys(win.alertSince)) win.alertSince[k] -= 2000;
        const j = { psi: r[0] === null ? { available: false, reason: "none" } : { available: true, io: r[0] === "" ? {} : { some10: r[0] } } };
        if (r[1] !== null) j.disk = { devices: Object.keys(r[1]).map(function (n) { return { name: n, rBps: 0, wBps: 0, rIops: 0, wIops: 0, busyPct: r[1][n] }; }) };
        win.ingest(j);
        const a = win.alerts.filter(function (x) { return x.key === "iopsi"; });
        return a.length ? [a[0].label, a[0].sev] : null;
    });
    return { said: said, log: win.alertLog.filter(function (x) { return x.key === "iopsi"; }).map(function (x) { return x.kind; }) };
})(%s, %d)"""


def six(some, drives):
    return [[some, drives]] * 6


NV = "nvme0n1"
TABLE = [          # name, readings, what the last one says
    *[("%s%% waiting, the drive is idle" % p, six(p, {NV: 0}), None) for p in (40, 90, 100)],
    ("90% waiting, the drive is all but idle (as measured beside a terminal)", six(90, {NV: 2.0, "sda": 0.4}), None),
    ("90% waiting, light work on the drive", six(90, {NV: 25}), None),
    ("40% waiting, the drive is busy", six(40, {NV: 95}), ["Storage stalls 40%", "warn"]),
    ("90% waiting, the drive is busy", six(90, {NV: 100}), ["Storage stalls 90%", "hot"]),
    ("100% waiting, the drive is busy", six(100, {NV: 100}), ["Storage stalls 100%", "hot"]),
    ("90% waiting, the drive at work half the time: no more than that is storage's", six(90, {NV: 50}), ["Storage stalls 50%", "warn"]),
    ("90% waiting, the drive just at the limit", six(90, {NV: 40}), ["Storage stalls 40%", "warn"]),
    ("90% waiting, the drive just under it", six(90, {NV: 39.9}), None),
    ("39.9% waiting, the drive is busy", six(39.9, {NV: 100}), None),
    ("nothing waits, the drive is busy", six(0, {NV: 100}), None),
    ("one drive idle, one busy", six(70, {NV: 0, "sda": 100}), ["Storage stalls 70%", "hot"]),
    ("one busy, one idle", six(70, {"sda": 100, NV: 0}), ["Storage stalls 70%", "hot"]),
    ("three idle drives", six(90, {NV: 0, "sda": 0, "sdb": 0}), None),
    ("a drive that does not say how busy it is, beside a busy one", six(70, {NV: None, "sda": 100}), ["Storage stalls 70%", "hot"]),
    ("only memory is busy (zram)", six(90, {NV: 0, "zram0": 100}), None),
    ("no drives in the reading", six(90, {}), None),
    ("no word about drives at all", six(90, None), None),
    ("the drives do not say how busy they are", six(90, {NV: None}), None),
    ("no waiting figure in the kernel", six(None, {NV: 100}), None),
    ("an empty waiting figure", six("", {NV: 100}), None),
    ("the drive's reading stops during a stall: nothing is claimed", six(90, {NV: 100}) + [[90, {NV: None}]], None),
    ("one quiet reading in the middle of a stall", six(90, {NV: 100}) + [[90, {NV: 0}]], ["Storage stalls 80%", "hot"]),
    ("one busy reading among idle ones", six(90, {NV: 0}) + [[90, {NV: 100}]], None),
]


def rule():
    print("== A. the rule")
    room = Room(QS, "Sysmon", "Bus.sysmonOpen = true")
    turn = six(90, {NV: 0}) + six(90, {NV: 100}) + six(90, {NV: 0})
    ragged = [[85, {NV: 100 if n % 2 else 30}] for n in range(12)]
    steps = [{"n": "open", "hold": 600, "until": "win.everLoaded", "most": 20000, "js": "win.paused = true"}]
    steps += [{"n": name, "quiet": True, "get": WALK % (json.dumps(rows), 0)} for name, rows, _ in TABLE]
    steps += [{"n": "turn", "quiet": True, "get": WALK % (json.dumps(turn), 0)},
              {"n": "held", "quiet": True, "get": WALK % (json.dumps(six(90, {NV: 0}) + [[90, {NV: 100}]] * 12), 10)},
              {"n": "ragged", "quiet": True, "get": WALK % (json.dumps(ragged), 10)},
              {"n": "zram_tile", "quiet": True,
               "js": "win.ingest({ disk: { devices: [{ name: 'nvme0n1', rBps: 0, wBps: 0, rIops: 0, wIops: 0, busyPct: 0 }, { name: 'zram0', rBps: 0, wBps: 0, rIops: 0, wIops: 0, busyPct: 100 }] } })",
               "hold": 200,
               "get": "(function () { var v = null; root.walk(function (it) { if (it.kicker === 'DISK' && it.value !== undefined) v = String(it.value); }); return { drive: win.driveBusy, disk: win.diskBusy, tile: v }; })()"}]
    try:
        said = room.run(steps, 150)
        ok(room.done(), "every step is walked", room.log[-800:])
        got = lambda n: (said.get(n) or {}).get("got") or {}          # noqa: E731
        for name, rows, want in TABLE:
            s = got(name).get("said")
            ok(bool(s) and len(s) == len(rows) and s[-1] == want and (want is not None or len(rows) > 6 or not any(s)), name + (": no warning" if want is None else ": " + want[0]), s)
        s = got("turn").get("said") or []
        up = [bool(x) for x in s]
        ok(len(s) == 18 and not any(up[:6]) and all(up[8:12]) and not any(up[15:]) and got("turn").get("log") == ["clear", "start"],
           "idle, busy, idle again: one warning, that starts and ends once", (s, got("turn").get("log")))
        up = [bool(x) for x in got("held").get("said") or []]
        ok(len(up) == 18 and not any(up[:11]) and all(up[14:]), "with a hold of 10 s it waits for them, counted from the drive's work and not from the kernel's figure", up)
        up = [bool(x) for x in got("ragged").get("said") or []]
        ok(len(up) == 12 and all(up[8:]), "a real stall whose drive works in bursts outlasts the hold", up)
        zt = got("zram_tile")
        ok(zt.get("drive") == 0 and zt.get("disk") == 100 and zt.get("tile") == "0",
           "PRP-0516: DISK tile uses driveBusy (excludes zram) instead of diskBusy", zt)
        ok(not room.errors(), "no complaint from the engine", room.errors()[:4])
    finally:
        room.close()


# ---------------------------------------------------------------- B. the whole way
# In front of the tree's helper: /proc/diskstats and /proc/pressure/io are invented, everything after them is its own.
# The scene is "<waiting> <drive busy, 0..1> <bytes a second>"; the counters grow by the clock, as the kernel's do.
STAND = '''import importlib.util, json, os, pathlib, sys, time
sp = importlib.util.spec_from_file_location("real", os.path.join(os.path.dirname(os.path.abspath(__file__)), "sysmon-io-real.py"))
real = importlib.util.module_from_spec(sp); sp.loader.exec_module(real)
st = pathlib.Path(os.environ["ST"])
some, busy, rate = (float(x) for x in (st / "scene").read_text().split())
def drives():
    keep = st / ("count-" + str(sys.argv[1]))
    c = json.loads(keep.read_text()) if keep.exists() else {"t": time.time(), "ms": 0.0, "sec": 0.0}
    d = time.time() - c["t"]
    c = {"t": c["t"] + d, "ms": c["ms"] + d * 1000 * busy, "sec": c["sec"] + d * rate / 512}
    keep.write_text(json.dumps(c))
    return {"nvme0n1": (int(c["sec"] / 8), int(c["sec"]), 0, 0, int(c["ms"])), "sda": (0, 0, 0, 0, 0)}
real._read_diskstats = drives
real._pressure = lambda: {"available": True, "io": {"some10": some, "some60": some, "some300": some}}
raise SystemExit(real.main())
'''
# (the log of the page keeps the words after the warning is over, so the warning itself is asked for, and its words on the screen)
UP = "win.alerts.some(function (x) { return x.key === 'iopsi'; })"
SEEN = ("({ up: " + UP + ", words: root.has('Storage stalls'), busy: win.diskBusy, some: win.ioPsi ? win.ioPsi.some10 : null, bytes: win.diskR, failed: win.snapFailed,"
        " log: win.alertLog.filter(function (x) { return x.key === 'iopsi'; }).map(function (x) { return x.kind; }) })")


def whole():
    print("== B. the whole way")
    room = Room(QS, "Sysmon", "Bus.sysmonOpen = true")
    (room.tree / "sysmon-io.py").rename(room.tree / "sysmon-io-real.py")
    (room.tree / "sysmon-io.py").write_text(STAND)
    (room.st / "scene").write_text("92 0 0")
    (room.home / ".config/nyxus/settings.json").write_text(json.dumps({"schema_version": 5, "look_set": "ice", "app_mon_alert_hold": 1, "app_mon_refresh_secs": 1}))
    scene = lambda s: "printf %%s '%s' > $ST/scene" % s          # noqa: E731
    steps = [{"n": "asleep", "hold": 6000, "until": "win.everLoaded && win.hist.t.length > 4", "most": 25000, "get": SEEN},
             {"n": "works", "sh": scene("92 1 80000000"), "hold": 500, "until": UP + " && root.has('Storage stalls')", "most": 25000, "get": SEEN},
             {"n": "asleep again", "sh": scene("92 0 0"), "hold": 500, "until": "!" + UP, "most": 25000, "get": SEEN},
             {"n": "still asleep", "hold": 4000, "until": "win.diskBusy === 0", "most": 9000, "get": SEEN},
             {"n": "hangs", "sh": scene("92 1 0"), "hold": 500, "until": UP + " && win.diskR === 0", "most": 25000, "get": SEEN}]
    try:
        said = room.run(steps, 150)
        ok(room.done(), "every step is walked", room.log[-800:])
        g = lambda n: (said.get(n) or {}).get("got") or {}          # noqa: E731
        met = lambda n: (said.get(n) or {}).get("met")          # noqa: E731
        x = g("asleep")
        ok(met("asleep") and x.get("some") == 92 and x.get("busy") == 0 and x.get("up") is False and x.get("words") is False and x.get("log") == [] and x.get("failed") is False, "92% waiting and the drives asleep: nothing is said", x)
        x = g("works")
        ok(met("works") and x.get("up") is True and x.get("words") is True and x.get("busy", 0) > 80 and x.get("bytes", 0) > 0, "the drive goes to work: the warning stands on the screen", x)
        ok(met("asleep again") and met("still asleep") and g("still asleep").get("up") is False and g("still asleep").get("log") == ["clear", "start"], "it rests, and 92% still wait: the warning goes and stays away", g("still asleep"))
        x = g("hangs")
        ok(met("hangs") and x.get("up") is True and x.get("bytes") == 0, "a drive that hangs, with no byte moved, is warned of", x)
        ok(not room.errors(), "no complaint from the engine", room.errors()[:4])
    finally:
        room.close()


if __name__ == "__main__":
    lacks = [t for t in ("qs", "cage") if not REAL[t]]
    if lacks:
        print("SKIP: needs " + ", ".join(lacks))
        sys.exit(77)
    rule()
    whole()
    print("%d failed" % bad if bad else "all good")
    sys.exit(1 if bad else 0)
