#!/usr/bin/env python3
"""T-0146, third round (VER-0416): the USB page counts DISKS in one list, and three smaller readings.

  1. USB: the headline, the "Drives" pill, "open" and the marks on the bus read one list of disks. A disk is the top
     parent lsblk gives: never a volume (one disk with three volumes read "Drives 3"), never an unlocked encrypted
     volume inside a part (read as a second drive), never the USB link (a two-disk dock read as one drive).
  2. Sharing: when `net usershare info` fails the tool says so and the page says the list could not be read.
  3. Backup: a damaged row in the record's "days" does not stop a run after the copy.
  4. Services' "Show" row, the Store's sentence and a failing pacman.

The watcher's and the page's own code is taken out of the QML and run in node on lsblk trees written here; the two
tools run with stand-in programs and a scratch HOME. No real drive, share, service or backup is touched.

    python3 tests/test_t0146_r3.py [quickshell tree]
"""
import importlib.machinery
import importlib.util
import json
import os
import re
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(sys.argv[1]) if len(sys.argv) > 1 else os.path.dirname(HERE)
SYSTEM_PATH = "/usr/local/bin:/usr/bin:/bin"
fails = 0


def ok(cond, what, extra=""):
    global fails
    if not cond:
        fails += 1
    print(("ok    " if cond else "FAIL  ") + what + ("" if cond or not extra else ": " + str(extra)[:900]))


def read(name):
    with open(os.path.join(ROOT, name), encoding="utf-8") as fh:
        return fh.read()


def braces(src, start):
    """The text from the first "{" at or after `start` to its matching "}" (both included)."""
    a = src.index("{", start)
    depth, i, quote = 0, a, ""
    while i < len(src):
        c = src[i]
        if quote:
            if c == "\\":
                i += 1
            elif c == quote:
                quote = ""
        elif c in "\"'`":
            quote = c
        elif c == "/" and src[i + 1] == "/":
            i = src.index("\n", i)
        elif c == "{":
            depth += 1
        elif c == "}":
            depth -= 1
            if depth == 0:
                return src[a:i + 1]
        i += 1
    raise ValueError("no closing brace")


def prop(src, name):
    """A `readonly property … name: { … }` body as a JS function expression."""
    m = re.search(r"readonly property \w+ %s: \{" % re.escape(name), src)
    if not m:
        raise ValueError("no property " + name)
    return "(function () " + braces(src, m.start()) + ")"


def func(src, name):
    m = re.search(r"\n    function %s\(([^)]*)\) \{" % re.escape(name), src)
    if not m:
        raise ValueError("no function " + name)
    return "function (%s) %s" % (m.group(1), braces(src, m.start()))


def between(src, a, b):
    i = src.index(a)
    return src[i + len(a):src.index(b, i + len(a))]


def node(code):
    pre = ('String.prototype.arg = function (v) { return this.replace(/%\\d/, String(v)); };'
           'const qsTr = function (s) { return s; }; const console2 = console;')
    r = subprocess.run(["node", "-e", pre + "console.log(JSON.stringify((function () {" + code + "})()));"],
                       capture_output=True, text=True, timeout=60)
    if r.returncode != 0:
        raise RuntimeError(r.stderr[-700:])
    return json.loads(r.stdout)


def section(name, fn):
    try:
        fn()
    except Exception as e:  # noqa: BLE001 - a page without the fix has no such code: that is a FAIL, not a crash
        ok(False, name + ": the page's code could be taken out and run", repr(e)[:500])


def stand_ins(work, tools):
    d = os.path.join(work, "stand-ins-%d" % len(os.listdir(work)))
    os.makedirs(d)
    for name, body in tools.items():
        p = os.path.join(d, name)
        with open(p, "w", encoding="utf-8") as fh:
            fh.write("#!/bin/sh\n# test stand-in (test_t0146_r3.py): the real tool is never run from this test\n%s\n" % body)
        os.chmod(p, 0o755)
    return d


def js_string(src, start_marker, end_marker):
    """A QML string built with + over several lines, as the text the shell gets."""
    expr = start_marker[-1] + between(src, start_marker, end_marker) + end_marker
    return node("return " + expr + ";")


# (the helpers above are the ones test_t0146_r2.py uses, kept here so each file runs by itself)
REPO = os.path.dirname(ROOT)


def part(name, size, fstype="", label="", mount=None, kids=None, **more):
    d = {"name": name, "path": more.pop("path", "/dev/" + name), "size": size, "fstype": fstype or None, "label": label or None, "mountpoint": mount,
         "rm": False, "hotplug": False, "tran": None, "vendor": None, "model": None}
    d.update(more)
    if kids:
        d["children"] = kids
    return d


GIB = 1024 ** 3
ELEMENTS = part("sdb", 8000 * GIB, hotplug=True, tran="usb", vendor="WD", model="Elements 25A3", kids=[
    part("sdb1", GIB // 5, "vfat", "EFI"), part("sdb2", 7900 * GIB, "ext4", "Archive", "/run/media/u/Archive"), part("sdb3", 12 * GIB, "ext4", "Scratch")])
STICK = part("sdc", 59 * GIB, "vfat", "STICK", rm=True, hotplug=True, tran="usb", vendor="Kingston", model="DataTraveler")
LOCKED = part("sdb", 2000 * GIB, hotplug=True, tran="usb", vendor="Seagate", model="Portable", kids=[part("sdb1", 2000 * GIB, "crypto_LUKS")])
UNLOCKED = part("sdb", 2000 * GIB, hotplug=True, tran="usb", vendor="Seagate", model="Portable", kids=[
    part("sdb1", 2000 * GIB, "crypto_LUKS", kids=[part("luks-0a1b", 2000 * GIB - 16 * 1024 ** 2, "ext4", "Secret", "/run/media/u/Secret", path="/dev/mapper/luks-0a1b")])])
DOCK = [part("sdb", 4000 * GIB, hotplug=True, tran="usb", vendor="ACME", model="Dual Bay", kids=[part("sdb1", 4000 * GIB, "ext4", "Left")]),
        part("sdc", 1000 * GIB, hotplug=True, tran="usb", vendor="ACME", model="Dual Bay", kids=[part("sdc1", 1000 * GIB, "ext4", "Right", "/run/media/u/Right")])]
READER_EMPTY = part("sdd", 0, rm=True, hotplug=True, tran="usb", vendor="Generic", model="Card Reader")
OTHERS = [part("nvme1n1", 1000 * GIB, hotplug=True, kids=[part("nvme1n1p1", GIB, "vfat", "BOOT"), part("nvme1n1p2", 990 * GIB, "ext4", "Fast", "/run/media/u/Fast")]),
          part("mmcblk0", 64 * GIB, rm=True, tran="mmc", kids=[part("mmcblk0p1", 60 * GIB, "exfat", "CARD"), part("mmcblk0p2", 2 * GIB, "ext4")]),
          part("mmcblk1", 32 * GIB, "vfat", "WHOLE", rm=True, tran="mmc"),
          part("nvme0n1", 2000 * GIB, kids=[part("nvme0n1p1", GIB, "vfat", "", "/boot"), part("nvme0n1p2", 1990 * GIB, "btrfs", "", "/")])]       # the computer's own disk: not removable


def usb(tree, gear):
    """The watcher's list from an lsblk tree, then the page's readings of it."""
    w, p = read("UsbWatch.qml"), read("SetPageUsb.qml")
    watch = "const watch = { devices: [], scanned: false, _dirty: true, notify: false }; const Sys = {};" + "".join(
        "watch.%s = %s;" % (n, func(w, n)) for n in ("_human", "_name", "_isRemovable", "_absorb"))
    fns = "".join("page.%s = %s;" % (n, func(p, n)) for n in ("diskName", "linkOf", "diskKey", "sizeBytes", "disksOf", "disksOfGear", "diskOfGear"))
    title = between(p, ": !UsbWatch.scanned ? qsTr(\"Looking at what is plugged in\")\n                     : ", "\n                sub:")
    pill = between(p, 'SetHero.Pill { label: qsTr("Drives"); value: ', ";\n")
    opened = between(p, "readonly property bool opened: ", "\n")
    label = between(p, "readonly property string label: ", "\n                            width: bus.cell")
    found = between(p, "            sub: (page.disks.length === 1\n", "\n                 + qsTr(")
    return node(watch + "watch._absorb(%s); const UsbWatch = { devices: watch.devices, scanned: true, lastError: '' };" % json.dumps(tree)
                + "const page = { gear: %s, kindWord: function (k) { return k; } }; %s page.disks = page.disksOf(UsbWatch.devices);" % (json.dumps(gear), fns)
                + "page.openCount = %s;" % between(p, "readonly property int openCount: ", "\n")
                + "return { vols: UsbWatch.devices.map(function (d) { return d.kernel + '@' + d.disk; }), n: page.disks.length, open: page.openCount,"
                  " names: page.disks.map(function (d) { return d.name; }), title: (%s), pill: (%s), found: (page.disks.length === 1\n%s,"
                  " marks: page.gear.map(function (g) { const node = { modelData: g, drive: page.diskOfGear(g), drives: page.disksOfGear(g) }; node.opened = (%s);"
                  " return { label: (%s), opened: node.opened, disks: node.drives.length }; }) };" % (title, pill, found, opened, label))


def link(i, name, disks, kind="drive"):
    return {"id": i, "name": name, "maker": "", "speed": 5000, "kind": kind, "disks": disks}


def test_usb():
    g = usb([ELEMENTS], [link("2-1", "Elements 25A3", ["sdb"])])
    ok(g["n"] == 1 and g["pill"] == "1 \u00b7 1 open" and g["title"] == "Elements 25A3" and g["found"] == "1 removable drive found" and g["marks"] == [{"label": "Elements 25A3", "opened": True, "disks": 1}],
       "USB: one disk with three volumes is 1 drive in the headline, the pill, the count below and on the bus", g)
    g = usb([ELEMENTS, STICK], [link("2-1", "Elements 25A3", ["sdb"]), link("1-4", "DataTraveler", ["sdc"])])
    ok(g["n"] == 2 and g["pill"] == "2 \u00b7 1 open" and g["title"] == "2 drives plugged in" and g["names"] == ["Elements 25A3", "DataTraveler"] and [m["opened"] for m in g["marks"]] == [True, False],
       "USB: a disk and a stick are 2 drives, 1 open, however many volumes they hold", g)
    g = usb([UNLOCKED], [link("2-1", "Portable", ["sdb"])])
    ok(g["n"] == 1 and g["open"] == 1 and g["pill"] == "1 \u00b7 1 open" and g["title"] == "Portable" and g["marks"] == [{"label": "Portable", "opened": True, "disks": 1}] and "luks-0a1b@sdb" in g["vols"],
       "USB: one encrypted disk, unlocked, is 1 drive and open (its inner volume lies on the same disk)", g)
    g = usb([UNLOCKED], [])
    ok(g["n"] == 1 and g["open"] == 1 and g["title"] != "2 drives plugged in", "USB: the same with no name from the bus is still 1 drive", g)
    g = usb([LOCKED], [link("2-1", "Portable", ["sdb"])])
    ok(g["n"] == 1 and g["open"] == 0 and g["pill"] == "1 \u00b7 0 open" and g["marks"][0]["opened"] is False, "USB: the same disk locked is 1 drive, not open", g)
    g = usb(DOCK, [link("2-2", "Dual Bay Dock", ["sdb", "sdc"])])
    ok(g["n"] == 2 and g["title"] == "2 drives plugged in" and g["names"] == ["Left", "Right"] and g["pill"] == "2 \u00b7 1 open"
       and g["marks"] == [{"label": "Dual Bay Dock", "opened": True, "disks": 2}],
       "USB: two disks in one dock are 2 drives, each by its own name; the dock is one mark on the bus, lit while one of them is open", g)
    g = usb([READER_EMPTY], [link("1-3", "Card Reader", ["sdd"])])
    ok(g["n"] == 0 and g["title"] == "No drive plugged in" and g["pill"] == "none right now" and g["marks"] == [{"label": "Card Reader", "opened": False, "disks": 0}],
       "USB: an empty card reader is a reader on the bus and no drive", g)
    g = usb([], [])
    ok(g["n"] == 0 and g["title"] == "Nothing plugged in" and g["pill"] == "none right now" and g["found"] == "0 removable drives found", "USB: nothing plugged in", g)
    g = usb(OTHERS, [])
    ok(g["n"] == 3 and g["names"] == ["Fast", "CARD", "WHOLE"] and g["pill"] == "3 \u00b7 1 open" and not any("nvme0n1" in v for v in g["vols"]),
       "USB: nvme and mmcblk disks are counted by disk (parts and a card formatted whole), and the computer's own disk is not there", g)
    p = read("SetPageUsb.qml")
    names = node("const page = {}; page.diskName = %s; return ['sdb1', 'sdb', 'sdaa12', 'nvme1n1p2', 'nvme1n1', 'mmcblk0p1', 'mmcblk1', 'loop3p1', 'luks-0a1b', ''].map(function (k) { return page.diskName({ kernel: k }); })"
                 ".concat([page.diskName({ kernel: 'luks-0a1b', disk: 'sdb' }), page.diskName(null)]);" % func(p, "diskName"))
    ok(names == ["sdb", "sdb", "sdaa", "nvme1n1", "nvme1n1", "mmcblk0", "mmcblk1", "loop3", "luks-0a1b", "", "sdb", ""],
       "USB: a list without the watcher's word is read by the kernel's names (sd, nvme, mmcblk), and the watcher's word wins", names)
    stage = p[p.index("sourceComponent: SetHero.Stage {"):p.index("// the summary row of the older look")]
    ok("UsbWatch.devices.length" not in stage, "USB: nothing on the stage counts volumes any more")


def share_status(tool, net_body):
    with tempfile.TemporaryDirectory() as work:
        d = stand_ins(work, {"net": net_body, "smbd": "exit 0", "systemctl": "exit 3"})
        r = subprocess.run([sys.executable, "-B", tool, "status"], capture_output=True, text=True, timeout=60,
                           env={"PATH": d + ":" + SYSTEM_PATH, "HOME": work, "LANG": "C.UTF-8"})
        return r.returncode, json.loads(r.stdout or "{}")


def test_sharing():
    tool = os.path.join(REPO, "bin", "nyxus-share")
    rc_bad, bad = share_status(tool, "echo 'usershares are currently disabled' >&2; exit 255")
    rc_ok, good = share_status(tool, "printf '[Music]\\npath=/srv/music\\ncomment=\\nusershare_acl=Everyone:R\\nguest_ok=n\\n'")
    rc_none, none = share_status(tool, "exit 0")
    ok(bad.get("sharesRead") is False and bad.get("shares") == [] and rc_bad == rc_ok == rc_none, "nyxus-share: a list that could not be read is said (sharesRead false), exit code as for a list that was", (rc_bad, rc_ok, bad))
    ok(good.get("sharesRead") is True and [s.get("name") for s in good.get("shares", [])] == ["Music"] and none.get("sharesRead") is True and none.get("shares") == [],
       "nyxus-share: a read list, with a folder or with none, says it was read", (good, none))
    src = read("SetPageSharing.qml")
    title = between(src, "title: page.statusFailed ?", "\n                sub:")
    sub = between(src, "\n                sub: page.statusFailed ?", "\n            }")
    says = between(src, 'name: qsTr("Folders")\n                        live: page.servingActive && page.statusRead\n                        says: ', "\n")
    pill = between(src, 'SetHero.Pill { label: qsTr("Folders"); value: ', "; go:")
    words = lambda page: node("const NearbyShare = { ready: false, devices: [] }; const page = %s; return { title: (page.statusFailed ? %s), sub: (page.statusFailed ? %s), says: (%s), pill: (%s) };"
                              % (json.dumps(page), title, sub, says, pill))
    # T-0242: the hero pill now waits for the status read (statusRead, the page's four-faces
    # repair) -- these fed states describe a status that HAS answered; no assertion changed.
    for on in (True, False):
        got = words({"statusRead": True, "statusFailed": False, "servingActive": on, "servingPossible": True, "sharesRead": False, "shares": []})
        said = " | ".join(got.values())
        ok(got["title"] == "The list of shared folders could not be read" and got["says"] == "could not be read" and got["pill"] == "could not be read"
           and "Nobody" not in said and "no folder is shared" not in said and "none shared" not in said and "Nothing is shared" not in said,
           "File sharing: with the list unread (server %s) the page says it could not be read, and nothing about what is shared" % ("on" if on else "off"), got)
    got = words({"statusRead": True, "statusFailed": False, "servingActive": True, "servingPossible": True, "sharesRead": True, "shares": []})
    ok(got["title"] == "The file server is on, no folder is shared" and got["pill"] == "none shared", "File sharing: a read, empty list reads as before", got)
    ok("Nobody can open anything" not in src and "page.sharesRead = j.sharesRead !== false" in src, "File sharing: the too strong sentence is gone, and an older tool that does not say reads as before")


def test_backup():
    loader = importlib.machinery.SourceFileLoader("nyxus_backup_r3", os.path.join(REPO, "bin", "nyxus-backup"))
    spec = importlib.util.spec_from_loader("nyxus_backup_r3", loader)
    mod = importlib.util.module_from_spec(spec)
    loader.exec_module(mod)
    run = {"when": "2026-12-23T02:00:07", "ok": True, "bytes": 1234}
    bad = []
    for row in ("garbage", ["a", "list"], None, 7, {}, {"runs": "x", "done": None, "failed": [1], "bytes": "many"}, {"runs": -4}, {"runs": 3, "done": 3, "failed": 0, "bytes": 10, "ok": True, "last": "2026-12-23T01:00:00"}):
        days = {"2026-12-23": row, "2026-12-22": "also damaged"}
        try:
            mod._day_add(days, run)
            d = days["2026-12-23"]
            if not (isinstance(d, dict) and d["runs"] >= 1 and d["done"] >= 1 and d["ok"] is True and d["last"] == run["when"] and days["2026-12-22"] == "also damaged"):
                bad.append((row, d))
        except Exception as e:  # noqa: BLE001
            bad.append((row, repr(e)))
    ok(not bad, "nyxus-backup: a damaged row in the day tally is begun again and the run is counted (no stop after the copy)", bad)
    whole = {"2026-12-23": {"runs": 3, "done": 3, "failed": 0, "bytes": 10, "ok": True, "last": "2026-12-23T01:00:00"}}
    mod._day_add(whole, dict(run, ok=False))
    ok(whole["2026-12-23"] == {"runs": 4, "done": 3, "failed": 1, "bytes": 1234, "ok": False, "last": run["when"]}, "nyxus-backup: a sound row is counted exactly as before", whole)
    mod._day_add(whole, {"when": "bad"})
    mod._day_add(whole, None)
    ok(len(whole) == 1, "nyxus-backup: a run without a day adds nothing")


def test_small():
    src = read("SetPageServices.qml")
    show = between(src, 'title: qsTr("Show")\n            sub: ', "\n\n")
    say = lambda page: node("const page = %s; return (%s);" % (json.dumps(page), show))
    ok(say({"probed": True, "scope": "user", "userError": "systemctl gave no answer", "systemError": "", "failedCount": 0}) == "This list could not be read"
       and say({"probed": True, "scope": "system", "userError": "", "systemError": "no", "failedCount": 0}) == "This list could not be read",
       "Services: the Show row does not say 'Nothing has failed' for a list that was not read")
    ok(say({"probed": True, "scope": "user", "userError": "", "systemError": "no", "failedCount": 0}) == "Nothing has failed"
       and say({"probed": True, "scope": "user", "userError": "", "systemError": "", "failedCount": 2}) == "2 have failed"
       and say({"probed": False, "scope": "user", "userError": "", "systemError": "", "failedCount": 0}) == "Reading the list", "Services: a read list reads as before")
    st = read("SetPageStore.qml")
    script = js_string(st, "id: shelfProc\n        running: false\n        command: [\"sh\", \"-c\", '", "echo \"$a $b $c\"'")
    out = {}
    with tempfile.TemporaryDirectory() as work:
        for name, body in {"fails": "exit 1", "native": 'case "$1" in -Qnq) echo a; echo b; echo c;; *) exit 1;; esac', "both": 'case "$1" in -Qnq) echo a; echo b;; *) echo y;; esac'}.items():
            d = stand_ins(work, {"pacman": body, "flatpak": "echo org.a.A"})
            out[name] = subprocess.run(["sh", "-c", script], capture_output=True, text=True, env={"PATH": d + ":" + SYSTEM_PATH}, timeout=30).stdout.split()
    ok(out["fails"] == ["-1", "-1", "1"], "Store: a failing pacman is not counted (it read 0 installed)", out)
    ok(out["native"] == ["3", "0", "1"] and out["both"] == ["2", "1", "1"], "Store: a working pacman is counted as before, also with no package from the AUR", out)
    says = re.findall(r'qsTr\("(no answer, not counted)"\)', st)
    longest_that_fits = "community packages hidden"
    ok(len(says) == 3 and len("no answer, not counted") <= len(longest_that_fits) and "Flatpak gave no answer, so its apps are not counted" not in st,
       "Store: the sentence for a shelf that gave no answer is no longer than the longest one that fits its tile at 960")


section("USB", test_usb)
section("File sharing", test_sharing)
section("Backup", test_backup)
section("Services and Store", test_small)
print("FAILED: %d" % fails if fails else "ALL PASS")
sys.exit(1 if fails else 0)
