#!/usr/bin/env python3
"""T-0162: a printer, a battery, the internet, the backup, a pulled drive, a full disk: said once, truly, and taken back.

Parts: the printer helper against a stand-in print service on a socket of its own; the rules in HealthGate.js; the
disk warning and the backup script on stand-ins; and the real QML in a headless compositor with its own HOME, buses
and stand-ins (tests/test_t0136_shellrun.py). Nothing on this computer is asked, printed or changed.

    python3 tests/test_t0162_notices.py       exit 0 = PASS
"""
import importlib.machinery
import importlib.util
import json
import os
import shutil
import socketserver
import struct
import subprocess
import sys
import tempfile
import threading
import time
from datetime import datetime, timedelta
from pathlib import Path

sys.dont_write_bytecode = True
ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tests"))
from test_t0136_shellrun import run, checker  # noqa: E402

ok, finish = checker("test_t0162_notices")
TMP = Path(tempfile.mkdtemp(prefix="t62-", dir=os.environ.get("XDG_RUNTIME_DIR") or None))


def group(fn):
    try:
        fn()
    except Exception as e:                          # noqa: BLE001 - a crash is a failure of that part
        ok(False, "%s: %s: %s" % (fn.__name__, type(e).__name__, e))


def load(rel, name):
    loader = importlib.machinery.SourceFileLoader(name, str(ROOT / rel))
    mod = importlib.util.module_from_spec(importlib.util.spec_from_loader(name, loader))
    loader.exec_module(mod)
    return mod


# ── the printer helper ──────────────────────────────────────────────────
def attrs(d):
    out = b"\x04"
    for name, value in d.items():
        for i, v in enumerate(value if isinstance(value, list) else [value]):
            raw = struct.pack(">i", v) if isinstance(v, int) else v.encode()
            n = b"" if i else name.encode()
            out += struct.pack(">BH", 0x21 if isinstance(v, int) else 0x42, len(n)) + n + struct.pack(">H", len(raw)) + raw
    return out


class Cups(socketserver.ThreadingMixIn, socketserver.UnixStreamServer):
    printers, status, chunked, ops = [], 0, False, []


class Answer(socketserver.StreamRequestHandler):
    def handle(self):
        n = 0
        while (h := self.rfile.readline()).strip():
            if h.lower().startswith(b"content-length"):
                n = int(h.split(b":")[1])
        body = self.rfile.read(n)
        self.server.ops.append(struct.unpack(">H", body[2:4])[0])
        data = struct.pack(">BBHI", 2, 0, self.server.status, 1) + b"\x01" + b"".join(map(attrs, self.server.printers)) + b"\x03"
        if self.server.chunked:
            self.wfile.write(b"HTTP/1.1 100 Continue\r\n\r\nHTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\n%x\r\n%s\r\n0\r\n\r\n" % (len(data), data))
        else:
            self.wfile.write(b"HTTP/1.1 200 OK\r\nContent-Length: %d\r\n\r\n" % len(data) + data)


def printer(**k):
    return {"printer-name": "Study", "printer-info": "Study printer", "printer-state": 3, "printer-state-reasons": "none",
            "queued-job-count": 0, "marker-names": ["tri-color cartridge", "black cartridge"], "marker-types": ["ink", "ink"],
            "marker-levels": [60, 55], "marker-low-levels": [2, 2], **{a.replace("_", "-"): v for a, v in k.items()}}


def helper():
    sock = str(TMP / "cups.sock")
    srv = Cups(sock, Answer)
    threading.Thread(target=srv.serve_forever, daemon=True).start()
    os.environ["NYXUS_CUPS_SOCK"] = sock
    pw = load("quickshell/printer-watch.py", "pw")

    def look(*ps, since=None, **k):
        srv.printers, srv.status, srv.chunked = list(ps), k.get("status", 0), k.get("chunked", False)
        return pw.look({} if since is None else since)
    d, wait = look(printer())
    ok(d["ok"] and d["printers"][0]["problem"] == "" and d["printers"][0]["low"] == [] and wait == 0, "a printer that is fine says nothing (%s)" % d)
    d, _ = look(printer(printer_state_reasons="media-empty-error"))
    ok(d["printers"][0]["problem"] == "", "out of paper, but nothing waits: nothing is said")
    for reason, want in (("media-empty-error", "paper"), ("media-needed", "paper"), ("media-jam-warning", "jam"), ("cover-open", "cover"), ("door-open-error", "cover"),
                         ("input-tray-missing", "tray"), ("marker-supply-empty-error", "ink"), ("toner-empty", "ink"), ("output-area-full", "full"),
                         ("media-empty-report", ""), ("marker-supply-empty-warning", ""), ("media-empty-warning", ""),
                         ("media-low-warning", ""), ("cups-waiting-for-job-completed", "")):
        d, _ = look(printer(printer_state_reasons=reason, queued_job_count=1))
        ok(d["printers"][0]["problem"] == want, "a job waits, %s: %r" % (reason, want))
    d, _ = look(printer(printer_state_reasons=["media-empty-error", "media-jam-error"], queued_job_count=1), chunked=True)
    ok(d["printers"][0]["problem"] == "jam", "the jam comes first, read from a chunked answer too")
    d, _ = look(printer(printer_state=5, printer_state_reasons="paused", queued_job_count=2))
    ok(d["printers"][0]["problem"] == "paused", "paused with a job waiting")
    d, _ = look(printer(printer_state=5, printer_state_reasons="media-empty-warning", queued_job_count=1))
    ok(d["printers"][0]["problem"] == "paper", "the same warning from a printer that has stopped")
    for reason in ("connecting-to-device", "offline-report"):
        since = {}
        d, wait = look(printer(printer_state_reasons=reason, queued_job_count=1), since=since)
        ok(d["printers"][0]["problem"] == "" and 0 < wait <= 60, "%s: not yet, look back in a minute" % reason)
        since = {k: v - 61 for k, v in since.items()}
        d, wait = look(printer(printer_state_reasons=reason, queued_job_count=1), since=since)
        ok(d["printers"][0]["problem"] == "offline" and wait == 0, "%s: still so after a minute, so it counts" % reason)
        look(printer(queued_job_count=1), since=since)
        ok(since == {}, "%s: over, and the minute starts afresh the next time" % reason)
    d, _ = look(printer(marker_levels=[10, 30], marker_low_levels=[-1, -1]))
    ok([x["ink"] for x in d["printers"][0]["low"]] == ["tri-color cartridge"], "low ink at 10 % when the printer gives no mark of its own")
    d, _ = look(printer(marker_levels=[-2, -3]))
    ok(d["printers"][0]["low"] == [] and d["printers"][0]["inks"] == [], "a level it does not say is no level")
    d, _ = look(printer(marker_levels=[-2, -3], printer_state_reasons="marker-supply-low-warning"))
    ok(d["printers"][0]["low"] == [{"ink": "", "pct": None}], "the printer's word alone is enough, without a made-up figure")
    d, _ = look(printer(marker_types=["ink", "waste-ink"], marker_levels=[50, 1]))
    ok(d["printers"][0]["low"] == [], "an empty waste box is not low ink")
    # after a sleep: the lease is asked for again, and the printers are looked at
    did, due = [], []
    glib = type("G", (), {"MainLoop": lambda self=None: None, "timeout_add_seconds": staticmethod(lambda s, f: due.append(f) or 1), "timeout_add": staticmethod(lambda ms, f: did.append("look") or 1)})
    st = pw.Stream(glib)
    st.renew = lambda: did.append("renew")
    for asleep in (True, False):
        st.slept(None, None, None, None, None, type("V", (), {"unpack": lambda self, v=asleep: (v,)})())
    ok(len(due) == 1 and due[0]() is False and did == ["renew", "look"], "awake again: a new lease and one look (%s)" % did)
    d, _ = look(status=0x0406)
    ok(d == {"ok": True, "printers": []}, "no printer is set up")
    d, _ = look(status=0x0503)
    ok(d["ok"] is False and "0x0503" in d["error"], "a refusal is a failure, not 'all fine'")
    srv.shutdown()
    srv.server_close()
    os.unlink(sock)
    ok(look()[0]["ok"] is False, "no print service: said")


def rules():
    js = (ROOT / "quickshell/HealthGate.js").read_text().replace(".pragma library", "")
    p = lambda low, inks: [{"name": "S", "label": "S", "low": low, "inks": inks}]          # noqa: E731
    i = lambda n: {"ink": "black", "pct": n}                                              # noqa: E731
    w = {"ink": "", "pct": None}
    r = subprocess.run([shutil.which("node"), "-e", js + """
      var out = [], t = {}; for (const ps of %s) { const r = inks(ps, t); t = r.told; out.push([r.say.length, r.gone.length]); }
      var b = {}, o2 = []; for (const g of %s) { const r = gadgets([{ key: "m", name: "Mouse", pct: g[0], charging: g[1] }], b); b = r.told; o2.push([r.say.length, r.gone.length]); }
      var one = oneEach([{ key: "/org/bluez/hci0/dev_AA_BB_CC_DD_EE_FF" }, { key: "hidpp_battery_0" }], [{ key: "AA:BB:CC:DD:EE:FF" }, { key: "11:22:33:44:55:66" }]).length;
      console.log(JSON.stringify([out, o2, one]));""" % (
        json.dumps([p([i(10)], [i(10)]), p([i(9)], [i(9)]), p([], [i(12)]), p([i(9)], [i(9)]), p([], [i(100)]), p([i(8)], [i(8)]), p([], [i(90)]), p([w], []), p([w], []), p([], []), p([w], [])]),
        json.dumps([[0, False], [60, False], [20, False], [19, False], [22, False], [18, False], [18, True], [40, True], [15, False], [35, False]]))],
        capture_output=True, text=True)
    ink, bat, one = json.loads(r.stdout or "[0,0,0]")
    ok(ink == [[1, 0], [0, 0], [0, 0], [0, 0], [0, 1], [1, 0], [0, 1], [1, 0], [0, 0], [0, 1], [1, 0]], "ink: once, no repeat around the mark, over with a new cartridge (%s%s)" % (ink, r.stderr[-300:]))
    ok(bat == [[0, 0], [0, 0], [1, 0], [0, 0], [0, 0], [0, 0], [0, 1], [0, 1], [1, 0], [0, 1]], "batteries: once per discharge, over on the charger (%s)" % bat)
    ok(one == 3, "headphones known twice are one thing")


# ── the disk warning ────────────────────────────────────────────────────
def smart():
    d = TMP / "smart"
    (d / "bin").mkdir(parents=True)
    log = d / "log"
    for t in ("logger", "busctl", "notify-send"):
        (d / "bin" / t).write_text('#!/bin/sh\necho "%s $*" >> "%s"\n[ %s = busctl ] && echo "b true"\nexit 0\n' % (t, log, t))
        (d / "bin" / t).chmod(0o755)
    run_dir = d / "run" / str(os.getuid())
    run_dir.mkdir(parents=True)
    import socket
    s = socket.socket(socket.AF_UNIX)
    s.bind(str(run_dir / "bus"))
    sysd = d / "sys"
    hw = sysd / "sys/class/nvme/nvme0/hwmon4"
    hw.mkdir(parents=True)
    (hw / "temp1_max").write_text("82850\n")
    (sysd / "dev").mkdir()
    (sysd / "proc").mkdir()
    (sysd / "proc/mounts").write_text("/dev/sdx1 /data ext4 rw 0 0\n")

    def warn(kind, dev, msg):
        log.write_text("")
        r = subprocess.run(["bash", str(ROOT / "bin/nyxus-smart-toast")], capture_output=True, text=True, timeout=20, env={
            "PATH": "%s:%s" % (d / "bin", os.environ["PATH"]), "NYXUS_TOAST_RUN": str(d / "run"), "NYXUS_SMART_STATE": str(d / "state"), "NYXUS_SMART_PATIENCE": "0",
            "NYXUS_SMART_SYS": str(sysd), "SMARTD_DEVICE": dev, "SMARTD_DEVICESTRING": dev, "SMARTD_FAILTYPE": kind, "SMARTD_MESSAGE": msg})
        assert (r.returncode, r.stdout, r.stderr) == (0, "", ""), r
        end = time.monotonic() + 3
        while time.monotonic() < end and "notify-send" not in log.read_text() and "nobody was told" not in log.read_text():
            time.sleep(0.05)
        return "notify-send" in log.read_text(), (d / "state/smart-warning.json").exists()
    hot = "Device: /dev/nvme0, Temperature %d Celsius reached critical limit of 55 Celsius (Min/Max 29/65!)"
    gone = "Device: %s [SAT], unable to open ATA device"
    ok(warn("Temperature", "/dev/nvme0", hot % 65) == (False, False), "65 C on a drive whose own limit is 82 C: only the journal")
    ok(warn("FailedOpenDevice", "/dev/sdc", gone % "/dev/sdc") == (False, False), "a drive that was unplugged is no failing disk")
    ok(warn("Temperature", "/dev/nvme0", hot % 84)[0], "84 C is told")
    ok(warn("Temperature", "/dev/sda", hot % 60)[0], "a drive that does not say its limit keeps smartd's")
    ok(warn("FailedOpenDevice", "/dev/sdx", gone % "/dev/sdx")[0], "gone while it is still mounted: told")
    ok(warn("FailedOpenDevice", "/dev/nvme1", gone % "/dev/nvme1")[0], "an NVMe disk that went away: told")
    (sysd / "dev/sdd").touch()
    ok(warn("FailedOpenDevice", "/dev/sdd", gone % "/dev/sdd")[0], "there, but it does not open: told")
    ok(warn("CurrentPendingSector", "/dev/sdc", "8 Currently unreadable (pending) sectors")[0], "every other warning is told as before")
    s.close()


# ── one full disk, one notice: DiskGuardian's; the background watcher keeps quiet about it ──
def one_disk():
    f = load("opt/nyxus/nyxus_sentry.py", "sentry_t0162")
    live, muffled = f.findings([{"name": "disk /", "level": "warn", "service": True, "detail": "9% free"},
                                {"name": "smart nvme0", "level": "fail", "service": True, "detail": "reallocated sectors"}])
    ok(set(live) == {"smart nvme0"} and "disk /" in muffled, "a full disk is left to the desktop's own card, a failing one is still told (%s)" % sorted(live))


# ── the nightly backup ──────────────────────────────────────────────────
def backup():
    home = TMP / "bk"
    for k in ("XDG_CONFIG_HOME", "XDG_STATE_HOME", "XDG_CACHE_HOME"):
        os.environ[k] = str(home / k)
    b = load("bin/nyxus-backup", "bk")
    now = datetime(2026, 12, 23, 3, 0)
    away = {"ran": [], "ok": True, "skipped": [{"target": "usb", "why": "the drive is not connected", "refused": False}]}
    good = {"ran": [{"target": "usb", "error": ""}], "ok": True, "skipped": []}
    st = {"runs": [{"ok": True, "when": now.isoformat()}]}
    said = [b.note_missed(st, away, now + timedelta(days=n)) for n in range(1, 8)]
    ok([bool(x) for x in said] == [False, False, True, False, False, False, False], "one notice, on the third day, and no second one (%s)" % said)
    ok("3 days old" in said[2] and "usb: the drive is not connected" in said[2], "it says how old and why")
    b.note_missed(st, good, now + timedelta(days=8))
    ok("missed" not in st, "a good night ends it")
    st = {"runs": []}
    ok([bool(b.note_missed(st, away, now + timedelta(days=n))) for n in range(5)] == [False, False, False, True, False], "never worked at all: counted from the first night")

    st = {"runs": [{"ok": True, "when": (now - timedelta(days=9)).isoformat()}]}
    ok([bool(b.note_missed(st, away, now + timedelta(days=n))) for n in range(4)] == [False, False, True, False], "nine days off, then on again: the first missed night is silent")
    # the timer starts 0 to 30 minutes after midnight, new every night: earlier each time is still the third night
    midnight = datetime(2026, 12, 1)
    late = [midnight + timedelta(days=n, minutes=m) for n, m in enumerate((25, 10, 5, 1))]
    for name, last in (("nine days off", -9), ("good the night before", -1)):
        st = {"runs": [{"ok": True, "when": (midnight + timedelta(days=last, minutes=29)).isoformat(timespec="seconds")}]}
        ok([bool(b.note_missed(st, away, t)) for t in late] == [False, False, True, False], name + ", each start earlier in its night: told on the third")

    # the whole nightly command
    said = []
    b.notify = lambda title, body, actions=None, icon="": said.append((title, body, actions)) or "open"
    opened = []
    b.open_native_settings = lambda key="backup": opened.append(key) or True
    b.pick_targets = lambda cfg, name, mount=True: [{"name": "usb", "reachable": False, "mismatch": False, "why": "the drive is not connected"}]
    b.write_json(b.CONFIG_FILE, {"targets": {"usb": {"label": "X"}}})
    b.write_json(b.STATE_FILE, {"last_run": None, "runs": [{"ok": True, "when": (datetime.now() - timedelta(days=4)).isoformat(timespec="seconds")}],
                                 "missed": {"since": (datetime.now() - timedelta(days=3)).isoformat(timespec="seconds"), "told": False}})
    args = lambda *x: b.build_parser().parse_args(["run", "--quiet", *x])                   # noqa: E731
    ok(b.cmd_run(args()) == 1 and said == [], "by hand: no notice, the person sees it")
    ok(b.cmd_run(args("--if-reachable")) == 0 and len(said) == 1 and opened == ["backup"], "at night: told, and its button opens Backup (%s)" % said)
    ok(b.cmd_run(args("--if-reachable")) == 0 and len(said) == 1, "the next night is silent")


# ── the shell itself ────────────────────────────────────────────────────
ENTRY = r'''
import Quickshell
import QtQuick
import "NetLogic.js" as L
ShellRoot {
    id: root
    LazyLoader { id: pwl; source: "PrinterWatch.qml"; active: true }
    readonly property var printerWatch: pwl.item
    property var cards: []
    property var back: []
    Connections { target: Sys; function onNotified(s, b, a) { root.cards.push(s + " / " + b); } }
    Connections { target: Bus; function onWithdrawToast(s) { root.back.push(s); } }
    function say(step, more) { console.log("T0136 " + JSON.stringify(Object.assign({ step: step, cards: root.cards, back: root.back }, more || {}))); root.cards = []; root.back = []; }
    function pr(problem, low, inks) { root.printerWatch._line(JSON.stringify({ ok: true, printers: [{ name: "S", label: "Study printer", jobs: 1, problem: problem, low: low || [], inks: inks || [] }] })); }
    function tree(kids) { return [{ name: "sdz", path: "/dev/sdz", tran: "usb", hotplug: true, vendor: "ACME", model: "Stick", children: kids }]; }
    function part(n, mount) { return { name: "sdz" + n, path: "/dev/sdz" + n, hotplug: true, fstype: "exfat", label: "PART" + n, size: 1000, mountpoint: mount }; }
    function went(k) { UsbWatch._happened("UDEV  [12.5] remove   /devices/pci0000:00/usb1/block/sdz/" + k + " (block)"); }
    function put(a, b, first) {      // unmounted and gone in the same moment: only the order tells
        [a, b].forEach(function (k) { if (first) UsbWatch._happened("umount /dev/" + k); root.went(k); if (!first) UsbWatch._happened("umount /dev/" + k); }); }
    function crypt() { var c = part(1, null); c.fstype = "crypto_LUKS";
        c.children = [{ name: "luks-1", kname: "dm-0", path: "/dev/mapper/luks-1", fstype: "ext4", label: "SECRET", size: 1000, mountpoint: "/m/s" }]; UsbWatch._absorb(root.tree([c])); }
    property var plan: [
        [2500, function () { root.say("start", { listening: root.printerWatch.hasPrinter, disks: DiskGuardian._drives.length }); root.pr("paper"); root.pr("paper"); }],
        [100, function () { root.say("paper"); root.pr("jam"); }],
        [100, function () { root.say("jam"); root.printerWatch._line('{"ok":false,"error":"x"}'); }],
        [100, function () { root.say("notknown"); root.pr(""); }],
        [100, function () { root.say("solved"); var i = { ink: "black cartridge", pct: 9 }; root.pr("", [i], [i]); root.pr("", [i], [i]); }],
        [100, function () { root.say("ink"); Sys.dnd = true; root.pr("cover"); }],
        [100, function () { root.say("dnd"); Sys.dnd = false; root.pr("");
                            BatteryWatch._gadgets([{ key: "m", name: "Mouse X", pct: 12, charging: false }]); BatteryWatch._gadgets([{ key: "m", name: "Mouse X", pct: 11, charging: false }]); }],
        [100, function () { root.say("mouse"); BatteryWatch._gadgets([{ key: "m", name: "Mouse X", pct: 90, charging: true }]); }],
        [100, function () { root.say("charged"); NetWatch._lost("The router does not answer."); }],
        [100, function () { root.say("lost", { offline: NetWatch.offline }); }],
        // the drive: put away properly, then pulled
        [100, function () { UsbWatch.scanned = true; UsbWatch.devices = []; UsbWatch._absorb(root.tree([root.part(1, "/m/1"), root.part(2, "/m/2")])); }],
        [100, function () { root.say("plugged"); root.put("sdz1", "sdz2", true); UsbWatch._absorb([]); }],
        [100, function () { root.say("ejected"); UsbWatch._absorb(root.tree([root.part(1, "/m/1"), root.part(2, null)])); }],
        [100, function () { root.say("again"); root.put("sdz1", "sdz2", false); UsbWatch._absorb([]); }],
        // an encrypted part: what is mounted has another name than what goes; then the shell's own Eject, and one that failed
        [100, function () { root.say("pulled"); root.crypt(); root.cards = []; root.went("sdz1"); root.went("sdz"); UsbWatch._happened("umount /dev/mapper/luks-1"); root.went("dm-0"); UsbWatch._absorb([]); }],
        [100, function () { root.say("cryptpulled"); root.crypt(); root.cards = []; UsbWatch._happened("umount /dev/mapper/luks-1"); root.went("dm-0"); root.went("sdz1"); UsbWatch._absorb([]); }],
        [100, function () { root.say("cryptaway"); root.crypt(); root.cards = []; UsbWatch._putAway["/dev/mapper/luks-1"] = true; root.went("sdz1"); UsbWatch._absorb([]); root.say("own", { left: Object.keys(UsbWatch._putAway).length }); }],
        [100, function () { var d = function (p) { return [{ key: "/", label: "System disk", size: 1e9, avail: 5e8, freePct: 50, level: 0 },
                                                           { key: "drive|D|1", label: "D", size: 1e9, avail: p * 1e7, freePct: p, level: DiskGuardian.levelFor(p) > 1 ? DiskGuardian.levelFor(p) : 0, drive: true, mount: "/m/d" }]; };
                            DiskGuardian.evaluate(d(1)); root.say("drivefull"); DiskGuardian.evaluate(d(40)); root.back = []; DiskGuardian.evaluate(d(4)); DiskGuardian.evaluate(d(4)); root.say("drivefills"); DiskGuardian.evaluate(d(40)); root.say("driveroom"); }],
        [100, function () { Sys.diskPercent = 99; Sys._maybeHealthToast(); root.say("health"); Qt.quit(); }]
    ]
    property int at: 0
    Component.onCompleted: { BatteryWatch.start(); UsbWatch.refresh(); DiskGuardian.start(); LinkWatch.start(); NetWatch.started = false; }
    Timer {
        id: tick
        interval: root.plan[0][0]; running: true
        onTriggered: { var f = root.plan[root.at][1]; root.at++; try { f(); } catch (e) { console.log("T0136 " + JSON.stringify({ step: "threw" + root.at, error: String(e) })); }
                       if (root.at < root.plan.length) { tick.interval = root.plan[root.at][0]; tick.restart(); } }
    }
}
'''


def shell():
    out, errs, log = run(ENTRY, settings={"usb_automount": False}, files={"printcap": "# none\n"}, env={"NYXUS_PRINTCAP": "@BIN@/../h/printcap"},
                         stubs={"lsblk": '#!/bin/sh\necho \'{"blockdevices":[]}\'\n', "findmnt": "#!/bin/sh\nsleep 60\n"})
    if out is None:
        return ok(False, "the live part cannot run here: %s" % errs)
    ok(errs == "", "no QML error (%s)" % errs)
    ok(not [s for s in out if s.startswith("threw")], "no step threw (%s)" % [out[s] for s in out if s.startswith("threw")])

    def step(s):
        return out.get(s, {"cards": ["missing"], "back": ["missing"]})

    def cards(s, *want):
        c = step(s)["cards"]
        return len(c) == len(want) and all(w in x for w, x in zip(want, c))
    ok(step("start").get("listening") is False and cards("start"), "no printer set up: no helper, and nothing is said at login (%s)" % step("start"))
    ok(cards("paper", "Study printer is out of paper / Put paper in the tray"), "out of paper: one card for two readings (%s)" % step("paper"))
    ok(cards("jam", "Paper jam in Study printer") and step("jam")["back"] == ["Study printer is out of paper"], "a jam takes its place (%s)" % step("jam"))
    ok(cards("notknown") and step("notknown")["back"] == [], "a failed reading says nothing and takes nothing back")
    ok(cards("solved") and step("solved")["back"] == ["Paper jam in Study printer"], "solved: the card goes")
    ok(cards("ink", "Study printer is low on ink / black cartridge 9%"), "low ink, once (%s)" % step("ink"))
    ok(cards("dnd"), "silent under Do Not Disturb (%s)" % step("dnd"))
    ok(cards("mouse", "Mouse X: battery low / 12% left"), "a mouse's battery, once (%s)" % step("mouse"))
    ok("Mouse X: battery low" in step("charged")["back"], "charged: the card goes")
    ok(cards("lost", "No internet / You are still connected to the network. The router does not answer."), "no internet, and where it ends (%s)" % step("lost"))
    ok(cards("plugged", "Connected", "Connected") or cards("plugged", "Connected"), "a drive goes in")
    ok(cards("ejected", "PART1 / Safely removed"), "unmounted first: safely removed, one card for two parts (%s)" % step("ejected"))
    ok(cards("pulled", "PART1 was pulled out while in use / Files"), "pulled: an honest warning, one card (%s)" % step("pulled"))
    ok(cards("cryptpulled", "SECRET was pulled out while in use / Files"), "an encrypted drive that was pulled (%s)" % step("cryptpulled"))
    ok(any(x.endswith(" / Safely removed") for x in step("cryptaway")["cards"]) and not any("pulled" in x for x in step("cryptaway")["cards"]), "an encrypted drive that was put away (%s)" % step("cryptaway"))
    ok(any(x.endswith(" / Safely removed") for x in step("own")["cards"]) and step("own").get("left") == 0, "the shell's own Eject is never called pulled (%s)" % step("own"))
    ok(cards("drivefull"), "a drive that was already full is left alone (%s)" % step("drivefull"))
    ok(cards("drivefills", "D is almost full"), "a drive that fills up is told once (%s)" % step("drivefills"))
    ok(step("driveroom")["back"] == ["D is almost full"], "room again: the card goes")
    ok(cards("health"), "the second full-disk card is gone (%s)" % step("health"))


for part in (helper, rules, smart, one_disk, backup, shell):
    group(part)
shutil.rmtree(TMP, ignore_errors=True)
finish()
