#!/usr/bin/env python3
"""T-0146, second round: six readings that were not true, each held to the input that showed it.

  1. Backup: 14 good nights in the tool's record read "10 of the last 14" (the tool listed ten runs), and ten runs
     today on top of 13 good nights read "1 of the last 14".
  2. Backup: six nights whose run broke off read "6 of the last 14 days have a backup".
  3. Services: with systemctl failing for one list the page said "All services are well".
  4. File sharing: server on and no folder said "Sharing 0 folders … with the password can open it".
  5. USB: one disk with three volumes was headed "3 drives plugged in" and named after its small boot part.
  6. Store: a failing flatpak was counted as "0 installed".

The page's own code is taken out of the QML and run (node for the sums and the words, sh for the two scripts) with
stand-in tools; no real service, share, drive or backup is touched. The backup tool runs with a scratch HOME.

    python3 tests/test_t0146_r2.py [quickshell tree]
"""
import json
import os
import re
import subprocess
import sys
import tempfile
from datetime import datetime, timedelta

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
            fh.write("#!/bin/sh\n# test stand-in (test_t0146_r2.py): the real tool is never run from this test\n%s\n" % body)
        os.chmod(p, 0o755)
    return d


def js_string(src, start_marker, end_marker):
    """A QML string built with + over several lines, as the text the shell gets."""
    expr = start_marker[-1] + between(src, start_marker, end_marker) + end_marker
    return node("return " + expr + ";")


# ── 1 + 2. Backup ────────────────────────────────────────────────────────────────────────────────────────────
def backup_page(days, runs):
    src = read("SetPageBackup.qml")
    code = ("const page = { nightSpan: 14, bkDays: %s, bkRuns: %s };" % (json.dumps(days), json.dumps(runs))
            # the page's clock (T-0243): the days are counted from the page's own today, here the moment of this run
            + "page.dayOf = (ms) => { const d = new Date(ms); return Math.round(Date.UTC(d.getFullYear(), d.getMonth(), d.getDate()) / 86400000); };"
              "page.dateOf = (day) => { const d = new Date(day * 86400000); return new Date(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate()); };"
              "page.dayNow = page.dayOf(Date.now());"
            + "page.nights = %s();" % prop(src, "nights")
            + "page.nightsKnown = %s();" % prop(src, "nightsKnown")
            + "page.nightsRan = %s();" % prop(src, "nightsRan")
            + "return { ran: page.nightsRan, known: page.nightsKnown, lit: page.nights.filter(function (n) { return n.ran > 0; }).length,"
              " bad: page.nights.filter(function (n) { return n.bad; }).length };")
    return node(code)


def tool_status(work, runs, days=None):
    tool = None
    for cand in (os.path.join(ROOT, "..", "bin", "nyxus-backup"), os.path.join(HERE, "..", "..", "bin", "nyxus-backup")):
        if os.path.isfile(cand):
            tool = cand
            break
    if tool is None:
        return None
    home = tempfile.mkdtemp(dir=work)
    os.makedirs(os.path.join(home, ".local/state/nyxus"))
    st = {"runs": runs[-30:], "last_run": runs[-1] if runs else None}
    if days is not None:
        st["days"] = days
    with open(os.path.join(home, ".local/state/nyxus/backup.json"), "w", encoding="utf-8") as fh:
        json.dump(st, fh)
    env = {"HOME": home, "PATH": SYSTEM_PATH, "LANG": "C.UTF-8"}
    r = subprocess.run([sys.executable, "-B", tool, "status", "--json"], capture_output=True, text=True, env=env, timeout=60)
    if r.returncode != 0:
        raise RuntimeError("nyxus-backup status rc %d: %s" % (r.returncode, r.stderr[-500:]))
    return json.loads(r.stdout)


def run_at(days_ago, hour=2, minute=0, good=True, size=1000):
    t = (datetime.now() - timedelta(days=days_ago)).replace(hour=hour, minute=minute, second=0, microsecond=0)
    return {"when": t.isoformat(timespec="seconds"), "ok": good, "targets": ["drive"], "sets": ["home"], "files": 3, "bytes": size, "skipped": []}


def test_backup():
    with tempfile.TemporaryDirectory() as work:
        nights14 = [run_at(d) for d in range(13, -1, -1)]
        s = tool_status(work, nights14)
        if s is None:
            print("SKIP  bin/nyxus-backup is not beside this tree: the tool's own answer was not run (the page's sums are, below)")
        else:
            ok(len(s["runs"]) == 10 and s["runs"] == nights14[-10:], "the tool's status still lists its last ten runs, as before", len(s["runs"]))
            ok(len(s.get("days", [])) == 14 and all(d["done"] == 1 and d["ok"] for d in s["days"]), "… and now tallies each of the last 14 days", s.get("days"))
            got = backup_page(s["days"], s["runs"])
            ok(got["ran"] == 14 and got["known"] == 14 and got["lit"] == 14, "Backup: 14 good nights read 14 of the last 14", got)
            # ten runs today on top of 13 good nights
            busy = [run_at(d) for d in range(13, 0, -1)] + [run_at(0, 0, m) for m in range(10)]
            s = tool_status(work, busy)
            got = backup_page(s["days"], s["runs"])
            ok(got["ran"] == 14 and got["known"] == 14, "Backup: ten runs today on top of 13 good nights read 14 of the last 14", got)
            # forty runs today push every night out of the kept runs: the tool's own per-day tally still has them
            days = {}
            many = [run_at(d) for d in range(13, 0, -1)] + [run_at(0, 0, m) for m in range(40)]
            for r in many:
                d = days.setdefault(r["when"][:10], {"runs": 0, "done": 0, "failed": 0, "bytes": 0, "ok": None, "last": ""})
                d["runs"] += 1; d["done"] += 1; d["bytes"] = 1000; d["ok"] = True; d["last"] = r["when"]
            s = tool_status(work, many, days)
            got = backup_page(s["days"], s["runs"])
            ok(got["ran"] == 14, "Backup: forty runs in a day do not push the nights out of the tally", got)
            # six nights that broke off and nothing else
            s = tool_status(work, [run_at(d, good=False) for d in range(5, -1, -1)])
            got = backup_page(s["days"], s["runs"])
            ok(got["ran"] == 0 and got["lit"] == 6 and got["bad"] == 6, "Backup: six failed nights are 0 days with a backup (and six red uprights)", got)
            mixed = [run_at(1, 2, 0, False), run_at(1, 9, 0, True), run_at(0, 2, 0, True), run_at(0, 9, 0, False)]
            s = tool_status(work, mixed)
            got = backup_page(s["days"], s["runs"])
            ok(got["ran"] == 2 and got["bad"] == 1, "Backup: a day counts when one of its runs finished; its newest run still colours it", got)
    # an older tool (no tally): what its ten runs reach is said, no more
    got = backup_page(None, [run_at(d) for d in range(9, -1, -1)])
    ok(got["ran"] == 10 and got["known"] == 10, "Backup, older tool: ten nights listed read 10 of the last 10, not 10 of 14", got)
    got = backup_page(None, [run_at(0, 0, m) for m in range(10)])
    ok(got["ran"] == 1 and got["known"] == 1, "Backup, older tool: ten runs today read 1 of the last 1", got)
    got = backup_page(None, [run_at(d, good=False) for d in range(5, -1, -1)])
    ok(got["ran"] == 0 and got["known"] == 14, "Backup, older tool: six failed nights are 0 of the last 14", got)
    src = read("SetPageBackup.qml")
    ok(".arg(page.nightsRan).arg(page.nightSpan)" not in src and src.count(".arg(page.nightsRan).arg(page.nightsKnown)") == 2,
       "Backup: both places that say the count say it of the days the record reaches")


# ── 3. Services ──────────────────────────────────────────────────────────────────────────────────────────────
def test_services():
    src = read("SetPageServices.qml")
    script = js_string(src, "readonly property string listScript:\n        '", "'fi'")
    parse = func(src, "parseOutput")
    plain = ('case "$*" in *--output=json*) exit 1;; *list-units*) echo "a.service loaded active running A thing"; echo "b.service loaded failed failed B thing";; '
             '*list-unit-files*) echo "a.service enabled enabled";; esac')
    cases = {"failing": "exit 1", "plain": plain, "silent and well": 'case "$*" in *--output=json*) exit 1;; esac; exit 0'}
    out = {}
    with tempfile.TemporaryDirectory() as work:
        for name, body in cases.items():
            d = stand_ins(work, {"systemctl": body})
            r = subprocess.run(["sh", "-c", script, "sh", "--system"], capture_output=True, text=True, env={"PATH": d + ":" + SYSTEM_PATH}, timeout=30)
            out[name] = node("const page = {}; const f = %s; const r = f(%s); return r === null ? null : r.units.map(function (u) { return u.unit + ':' + u.active; });"
                             % (parse, json.dumps(r.stdout)))
    ok(out["failing"] is None, "Services: a systemctl that fails is a list that could not be read, not an empty list", out["failing"])
    ok(out["plain"] == ["b.service:failed", "a.service:active"], "Services: an older systemctl's plain list is still read", out["plain"])
    ok(out["silent and well"] == [], "Services: a systemctl that answers with no service is an empty list", out["silent and well"])
    title = between(src, "title: !page.bothProbed ?", "\n                    sub:")
    words = lambda page: node("const page = %s; return { title: (!page.bothProbed ? %s), tone: (%s) };" % (
        json.dumps(page), title, between(src, 'name: qsTr("Services")\n            tone: ', "\n")))
    base = {"bothProbed": True, "noneRead": False, "failedAll": [], "mine": {"total": 40, "run": 12}, "theirs": {"total": 0, "run": 0},
            "userError": "", "systemError": "The system services could not be read.", "oneUnread": "The system services could not be read."}
    got = words(base)
    ok(got["title"] == "The system services could not be read." and got["tone"] == "bad", "Services: one list unreadable is the headline, in the bad tone", got)
    got = words(dict(base, failedAll=[{"unit": "x.service", "scope": "user"}]))
    ok(got["title"] == "The system services could not be read.", "Services: … and it comes before a failed service of the list that was read", got)
    got = words(dict(base, systemError="", oneUnread="", theirs={"total": 90, "run": 30}))
    ok(got["title"] == "All services are well" and got["tone"] == "ok", "Services: both lists read and nothing failed is still well", got)
    ok('readonly property string oneUnread: !page.bothProbed || page.noneRead ? "" : page.userError !== "" ? page.userError : page.systemError' in src,
       "Services: oneUnread is the error of the list that was not read")
    ok('page.oneUnread === "" ? String(page.mine.run + page.theirs.run) : ""' in src, "Services: with a list unread, Running is not given as if both were counted")


# ── 4. File sharing ──────────────────────────────────────────────────────────────────────────────────────────
# T-0242: the page's hero pill now waits for the status read (statusRead, its four-faces repair) —
# these fed states describe a status that HAS answered, so they carry statusRead; no assertion changed.
def test_sharing():
    src = read("SetPageSharing.qml")
    title = between(src, "title: page.statusFailed ?", "\n                sub:")
    sub = between(src, "\n                sub: page.statusFailed ?", "\n            }")
    says = between(src, 'name: qsTr("Folders")\n                        live: page.servingActive && page.statusRead\n                        says: ', "\n")
    pill = between(src, 'SetHero.Pill { label: qsTr("Folders"); value: ', "; go:")
    tone = between(src, 'name: qsTr("File sharing")\n            readonly property int room: stage.wide ? 4 : 2\n            tone: ', "\n")
    words = lambda page: node("const NearbyShare = { ready: false, devices: [] }; const page = %s; return { title: (page.statusFailed ? %s), sub: (page.statusFailed ? %s), says: (%s), pill: (%s), tone: (%s) };"
                              % (json.dumps(page), title, sub, says, pill, tone))
    got = words({"statusRead": True, "statusFailed": False, "servingActive": True, "servingPossible": True, "sharesRead": True, "shares": []})
    all_of = " | ".join(str(v) for v in got.values())
    ok(got["title"] == "The file server is on, no folder is shared" and "Sharing 0" not in all_of and "with the password" not in all_of
       and "open to your network" not in all_of and got["tone"] == "dim" and got["pill"] == "none shared" and got["says"] == "no folder is shared",
       "File sharing: server on and no folder says exactly that, once, and nothing about who can open what", got)
    got = words({"statusRead": True, "statusFailed": False, "servingActive": True, "servingPossible": True, "sharesRead": True, "shares": [{"name": "Music"}, {"name": "Films"}]})
    ok(got["title"] == "Sharing 2 folders" and got["sub"].endswith("can open them") and got["pill"].startswith("2") and "open to your network" in got["pill"] and got["tone"] == "ok" and got["says"] == "",
       "File sharing: two folders shared reads as before", got)
    got = words({"statusRead": True, "statusFailed": False, "servingActive": False, "servingPossible": True, "sharesRead": True, "shares": [{"name": "Music"}]})
    ok(got["title"] == "Nothing is shared" and got["says"] == "nobody can open them" and "nobody can open them" in got["pill"], "File sharing: a folder set up with the server off is open to nobody", got)


# ── 5. USB ───────────────────────────────────────────────────────────────────────────────────────────────────
def test_usb():
    src = read("SetPageUsb.qml")
    fns = "".join("page.%s = %s;" % (n, func(src, n)) for n in ("diskName", "linkOf", "diskKey", "sizeBytes", "disksOf", "speedName"))
    title = between(src, ": !UsbWatch.scanned ? qsTr(\"Looking at what is plugged in\")\n                     : ", "\n                sub:")
    sub = between(src, "                   : page.slowDrive !== null ? ", "\n")
    run = lambda gear, devs: node("const page = { gear: %s }; %s const UsbWatch = { devices: %s, scanned: true, lastError: '' }; page.disks = page.disksOf(UsbWatch.devices);"
                                  "page.slowDrive = %s(); return { n: page.disks.length, names: page.disks.map(function (d) { return d.name; }), vols: page.disks.map(function (d) { return d.vols.length; }),"
                                  " title: (%s), slow: page.slowDrive === null ? '' : (%s) };" % (json.dumps(gear), fns, json.dumps(devs), prop(src, "slowDrive"), title, sub))
    vols = [{"kernel": "sdb1", "name": "EFI", "size": "200 MiB", "mount": "", "path": "/dev/sdb1"},
            {"kernel": "sdb2", "name": "Archive", "size": "7.3 TiB", "mount": "/run/media/u/Archive", "path": "/dev/sdb2"},
            {"kernel": "sdb3", "name": "Scratch", "size": "12 GiB", "mount": "", "path": "/dev/sdb3"}]
    gear = [{"id": "2-1", "name": "Elements 25A3", "maker": "Western Digital", "speed": 5000, "kind": "drive", "disks": ["sdb"]}]
    got = run(gear, vols)
    ok(got["n"] == 1 and got["vols"] == [3] and got["title"] == "Elements 25A3", "USB: one disk with three volumes is one drive, named by its own product name", got)
    got = run([], vols)
    ok(got["n"] == 1 and got["title"] == "Archive", "USB: with no name from the bus the disk goes by its largest volume, not its boot part", got)
    two = vols + [{"kernel": "mmcblk0p1", "name": "CARD", "size": "59 GiB", "mount": "", "path": "/dev/mmcblk0p1"},
                  {"kernel": "mmcblk0p2", "name": "more", "size": "1 GiB", "mount": "", "path": "/dev/mmcblk0p2"}]
    got = run(gear, two)
    ok(got["n"] == 2 and got["title"] == "2 drives plugged in" and got["names"] == ["Elements 25A3", "CARD"], "USB: a disk and a card are two drives, however many volumes they hold", got)
    got = run([dict(gear[0], speed=12)], vols)
    ok(got["slow"].startswith("Elements 25A3 runs at USB 1 speed."), "USB: a drive linked at 12 Mbit/s runs at USB 1 speed, said of the disk", got)
    got = run([dict(gear[0], speed=480)], vols)
    ok(got["slow"].startswith("Elements 25A3 runs at USB 2 speed."), "USB: a drive linked at 480 Mbit/s runs at USB 2 speed", got)
    ok("page.diskOfGear(node.modelData)" in src, "USB: the drive on the bus line carries the disk's name too")


# ── 6. Store ─────────────────────────────────────────────────────────────────────────────────────────────────
def test_store():
    src = read("SetPageStore.qml")
    script = js_string(src, "id: shelfProc\n        running: false\n        command: [\"sh\", \"-c\", '", "echo \"$a $b $c\"'")
    out = {}
    with tempfile.TemporaryDirectory() as work:
        for name, body in {"fails": "exit 1", "three": "echo org.a.A; echo org.b.B; echo org.c.C", "none": "exit 0"}.items():
            d = stand_ins(work, {"flatpak": body, "pacman": "echo one; echo two"})
            r = subprocess.run(["sh", "-c", script], capture_output=True, text=True, env={"PATH": d + ":" + SYSTEM_PATH}, timeout=30)
            out[name] = r.stdout.split()
        d = stand_ins(work, {"pacman": "echo one"})
        tools = stand_ins(work, {})
        for t in ("sh", "wc", "grep", "timeout", "printf"):
            for p in SYSTEM_PATH.split(":"):
                if os.access(os.path.join(p, t), os.X_OK):
                    os.symlink(os.path.join(p, t), os.path.join(tools, t))
                    break
        r = subprocess.run(["sh", "-c", script], capture_output=True, text=True, env={"PATH": d + ":" + tools}, timeout=30)
        out["absent"] = r.stdout.split()
    ok(out["fails"][2:] == ["-1"], "Store: a flatpak that fails is not counted (-1), it is not 0 installed", out["fails"])
    ok(out["three"] == ["2", "2", "3"], "Store: three Flatpak apps are 3, and the two package counts are as before", out["three"])
    ok(out["none"][2:] == ["0"], "Store: a flatpak that answers with no app is 0", out["none"])
    ok(out["absent"][2:] == ["-2"], "Store: no flatpak at all is still -2 (not installed)", out["absent"])
    ok("page.shelvesRead && page.shelfCount.flatpak === -1 ? qsTr(" in src, "Store: the shelf says that Flatpak gave no answer")


def test_shortcuts():
    src = read("SetPageShortcuts.qml")
    ok(src.count('page.unread ? qsTr("not known") : page.') == 2, "Shortcuts: with the list unread the two pills say not known, not that every key has one job")


section("Backup", test_backup)
section("Services", test_services)
section("File sharing", test_sharing)
section("USB", test_usb)
section("Store", test_store)
section("Shortcuts", test_shortcuts)
print("FAILED: %d" % fails if fails else "ALL PASS")
sys.exit(1 if fails else 0)
