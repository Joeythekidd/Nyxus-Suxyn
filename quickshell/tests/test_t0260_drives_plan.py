#!/usr/bin/env python3
"""T-0260: Settings > Drives. A format plan belongs to one drive and to one question, and only that drive can be erased by it.

The page is loaded for real in one sealed window. Every tool is a stand-in: `python3` answers the page's questions from files and
only WRITES DOWN a format, `lsblk` says which device stands at a path, gdbus and udisksctl refuse. No format code is ever run.
  late       B is opened while the plan of A is on its way: B is asked for at once, A's answer changes nothing
  reopened   the form is closed and opened again on the same drive: the answer to the first question changes nothing
  re-read    the list is read again meanwhile: the same, and a plan that stands is asked for again
  swapped    another stick comes to stand at the same path between the plan and Erase: it is not erased, and has to be confirmed anew
  afterwards a drive was formatted, and another stick stands there before the page has read again: it needs a plan of its own,
             also when who it is cannot be read (lsblk hangs, or fails); two unreadable identities are not the same drive
  endless    a plan that never comes has a time limit, says so, and there is no Erase
Answers are held back by a file and let go by a step, so neither the speed of the machine nor the hour matters.
Usage: python3 -I -B tests/test_t0260_drives_plan.py [the quickshell folder]
"""
import fcntl, importlib.util, json, os, pathlib, shutil, subprocess, sys

spec = importlib.util.spec_from_file_location("t0243_repairs", pathlib.Path(__file__).resolve().with_name("test_t0243_repairs.py"))
R = importlib.util.module_from_spec(spec)
spec.loader.exec_module(R)
H, RUN, QS, ok, step = R.H, R.RUN, R.QS, R.ok, R.step
D = RUN / "drives"

# $1 is the helper, $2 its verb, $3 the path. A question is numbered; hold-N keeps the answer to the N-th back until free-N is there.
PYTHON = r"""#!/bin/sh
D="%s"
case "$2" in
disks-list) while [ -e "$D/hold-list" ]; do sleep 0.05; done; cat "$D/list";;
disk-format-plan)
    n=1; while ! mkdir "$D/ask-$n"; do n=$((n+1)); done 2>>"$D/noise"
    b=$(basename "$3"); cat "$D/plan-$b" > "$D/answer-$n"; : > "$D/got-$n"
    echo "ASK $n $b" >> "$D/calls"
    if [ -e "$D/hold-$n" ]; then
        # what is on the drive was read above: the answer is of that moment, however late it is given
        while [ ! -e "$D/free-$n" ]; do sleep 0.05; done
    fi
    cat "$D/answer-$n"; echo "SAID $n" >> "$D/calls";;
disk-format) shift; [ -e "$D/slow-list" ] && : > "$D/hold-list"; echo "ERASE $*" >> "$D/calls"; echo '{"ok": true, "log": [], "result": "stand-in: nothing was erased"}';;
*) echo '{"ok": false, "error": "stand-in"}';;
esac
"""
LSBLK = r"""#!/bin/sh
D="%s"
for a; do last=$a; done
case "$*" in *DISK-SEQ*) [ -e "$D/hang" ] && exec sleep 60; [ -e "$D/fail" ] && exit 1; cat "$D/who-$(basename "$last")";; *) echo '{"blockdevices": []}';; esac
"""


def disk(name, model, size, part):
    return {"name": name, "path": "/dev/" + name, "type": "disk", "model": model, "tran": "usb", "size": size * H.G, "sizeText": "%d GB" % size, "removable": True, "rm": True, "hotplug": True,
            "ro": False, "system": False, "systemWhy": [], "mounted": [], "formatOk": True, "formatWhy": [],
            "parts": [{"name": name + "1", "path": "/dev/%s1" % name, "type": "part", "fstype": "exfat", "label": part, "uuid": part, "size": size * H.G, "sizeText": "%d GB" % size,
                       "used": 0, "usedText": "", "mounts": [], "mounted": False, "system": False}]}


def plan(d):
    return {"ok": True, "eligible": True, "reasons": [], "disk": {k: d[k] for k in ("name", "path", "model", "sizeText", "tran")},
            "erase": [{"name": p["name"], "text": "%s holds %s" % (p["name"], p["label"])} for p in d["parts"]], "confirmWord": d["name"], "dryRun": False}


def put(name, text):
    """A file that is put down under its name in one move by a step."""
    f = RUN / "keep" / ("d-%s-%d" % (name, len(R.STEPS)))
    f.write_text(text + "\n")
    return '/usr/bin/cp "%s" "%s/%s.new" && /usr/bin/mv "%s/%s.new" "%s/%s"; ' % (f, D, name, D, name, D, name)


def stick(d, who):
    return put("plan-" + d["name"], json.dumps(plan(d))) + put("who-" + d["name"], who)


def listed(*ds):
    return put("list", json.dumps({"ok": True, "dryRun": False, "types": [], "disks": list(ds)}))


HOLD = 'for n in 1 2 3 4 5 6 7 8 9; do [ -e "%s/ask-$n" ] || { : > "%s/hold-$n"; echo $n > "%s/held"; break; }; done; ' % (D, D, D)
FREE = ': > "%s/free-$(cat "%s/held")"; ' % (D, D)
ASKED = 'i=0; while [ ! -e "%s/got-$(cat "%s/held")" ] && [ $i -lt 600 ]; do sleep 0.05; i=$((i+1)); done; ' % (D, D)
MARK = 'echo "MARK %s" >> "' + str(D) + '/calls"; '
OPEN = "page.openFormat(page.disks.filter(function (d) { return d.name === '%s'; })[0]);"
READY = "page.plan !== null && page.plan.eligible && page.plan.disk.name === '%s' && page.fmtDisk === '%s'"
NEW = 'rm -rf "%s"/ask-* "%s"/got-* "%s"/hold-* "%s"/free-* "%s"/held; ' % (D, D, D, D, D)


# lsblk leaves a blank for a column it cannot fill: an older kernel has no DISK-SEQ, many sticks have no serial number
SAME = (("the same drive", "11 AAA 16"), ("the same drive without an arrival number", " AAA eui.1 Alpha 16"), ("the same drive without a serial number", "11   Alpha 16"), ("the same drive without a size", "11 AAA  Alpha "))


def story():
    a, b = disk("sdb", "Alpha", 16, "Letters"), disk("sdc", "Beta", 32, "Photos")
    c = disk("sdb", "Gamma", 64, "Wedding")
    twin = disk("sdb", "Alpha", 16, "Letters")                       # the same make, size and even the same contents: only the arrival differs
    page = "SetPageDrives.qml"

    # 1 late
    step("Drives is up", page, sh=listed(a, b) + stick(a, "11 AAA 16") + stick(b, "12 BBB 32"), is_="page.disks.length === 2")
    step("late: the plan of the first drive is on its way", sh=HOLD, js=OPEN % "sdb", want=["Checking sdb"], is_="page.plan === null")
    step("late: the second is opened meanwhile, and its own plan comes at once", sh=ASKED, js=OPEN % "sdc", want=["sdc1 holds Photos", "Type sdc to confirm"], never=["holds Letters", "Type sdb to confirm"], is_=READY % ("sdc", "sdc"))
    step("late: the name of the second is typed", js="page.fmtConfirm = 'sdc';", is_="page.confirmMatches")
    step("late: the first answer comes now, and changes nothing", sh=FREE + "sleep 1; ", want=["sdc1 holds Photos"], never=["Type sdb to confirm"], is_=READY % ("sdc", "sdc") + " && page.confirmMatches", least=8)
    step("late: the form is closed", js="page.closeFormat();", is_="page.plan === null && page.fmtDisk === ''")

    # 2 closed and opened again: the held answer is of what was on it then
    old, new = disk("sdb", "Alpha", 16, "Before"), a
    step("reopened: asked once", sh=NEW + stick(old, "11 AAA 16") + HOLD, js=OPEN % "sdb", want=["Checking sdb"])
    step("reopened: closed and opened again, it is asked again at once", sh=ASKED + stick(new, "11 AAA 16"), js="page.closeFormat(); " + OPEN % "sdb", want=["sdb1 holds Letters"], never=["holds Before"], is_=READY % ("sdb", "sdb"))
    step("reopened: the first answer changes nothing", sh=FREE + "sleep 1; ", want=["sdb1 holds Letters"], never=["holds Before"], least=8)
    step("reopened: closed", js="page.closeFormat();")

    # 3 the list is read again
    step("re-read: asked once", sh=NEW + stick(old, "11 AAA 16") + HOLD, js=OPEN % "sdb", want=["Checking sdb"])
    step("re-read: the list comes again, and the plan is asked for again", sh=ASKED + stick(new, "11 AAA 16"), js="page.reload();", want=["sdb1 holds Letters"], never=["holds Before"], is_=READY % ("sdb", "sdb"))
    step("re-read: the first answer changes nothing", sh=FREE + "sleep 1; ", want=["sdb1 holds Letters"], never=["holds Before"], least=8)
    step("re-read: the name is typed", js="page.fmtConfirm = 'sdb';", is_="page.confirmMatches")
    step("re-read: the same drive answers again, and the name stays", js="page.reload();", is_="page.confirmMatches && page.fmtConfirm === 'sdb'", least=8)
    step("re-read: another drive stands there now, its plan is shown and the name is asked for anew", sh=listed(c, b) + stick(c, "13 CCC 64"), js="page.reload();", want=["sdb1 holds Wedding", "Gamma"], never=["holds Letters"], is_="page.fmtConfirm === '' && !page.confirmMatches")
    step("re-read: closed", js="page.closeFormat();")

    # 4 swapped between the plan and Erase, and the page has not heard of it
    for what, other, who in (("another make", c, "14 CCC 64"), ("its twin", twin, "15 AAA 16"), ("one that cannot be told", twin, "")):
        step("swapped, %s: planned and confirmed" % what, sh=NEW + listed(a, b) + stick(a, "11 AAA 16"), js="page.reload(); " + OPEN % "sdb", want=["sdb1 holds Letters"], is_=READY % ("sdb", "sdb"))
        step("swapped, %s: the name is typed" % what, js="page.fmtConfirm = 'sdb';", is_="page.confirmMatches")
        step("swapped, %s: Erase is refused and says why" % what, sh=MARK % ("SWAP " + what) + stick(other, who), js="page.runFormat();", want=["Nothing was erased"], is_="!page.fmtRunning && !page.confirmMatches")
        step("swapped, %s: closed" % what, sh=MARK % "END", js="page.closeFormat();")
    # and the one that was looked at is erased
    for what, who in SAME:
        step("%s: planned" % what, sh=NEW + listed(a, b) + stick(a, who), js="page.reload(); " + OPEN % "sdb", is_=READY % ("sdb", "sdb"))
        step("%s: the name is typed" % what, js="page.fmtConfirm = 'sdb';", is_="page.confirmMatches")
        step("%s: Erase goes to it" % what, sh=MARK % what, js="page.fmtLabel = 'MY STICK'; page.runFormat();", want=["stand-in: nothing was erased"], is_="!page.fmtRunning && page.fmtConfirm === ''")
        step("%s: closed" % what, sh=MARK % "END", js="page.closeFormat();")
    step("nothing but blanks is no identity: it cannot be confirmed", sh=NEW + stick(a, "    "), js=OPEN % "sdb", want=["could not be read which drive"], never=["Type sdb to confirm"], is_="!page.confirmMatches")

    # after a good format, and before the page has read the list again, another stick stands there
    for what, how in (("hangs", "hang"), ("fails", "fail")):
        page_ = "afterwards, the identity %s: " % what
        step(page_ + "planned", sh=NEW + listed(a, b) + stick(a, "11 AAA 16"), js="page.reload(); " + OPEN % "sdb", is_=READY % ("sdb", "sdb") + " && !page.planAsked")
        step(page_ + "the name is typed", js="page.fmtConfirm = 'sdb';", is_="page.confirmMatches")
        step(page_ + "formatted, and the list is slow to come", sh=': > "%s/slow-list"; ' % D, js="page.runFormat();", want=["stand-in: nothing was erased"], is_="!page.fmtRunning")
        step(page_ + "typed again on the old plan, nothing goes", sh=MARK % ("AFTER " + what) + ': > "%s/%s"; ' % (D, how) + stick(c, "14 CCC 64"),
             js="page.fmtConfirm = 'sdb'; page.runFormat();", is_="!page.fmtRunning && !page.confirmMatches", least=8)
        step(page_ + "the list is there, the drive cannot be told, and there is no Erase", sh=MARK % "END" + 'rm -f "%s/slow-list" "%s/hold-list"; ' % (D, D),
             want=["Formatted"], never=["Type sdb to confirm", "holds Letters"], is_="!page.planAsked && page.plan !== null && !page.plan.eligible && !page.confirmMatches")
        step(page_ + "it can be told again: its own plan", sh='rm -f "%s/%s"; ' % (D, how), js="page.reload();", want=["sdb1 holds Wedding"], is_="page.fmtConfirm === '' && !page.confirmMatches")
        step(page_ + "closed", js="page.closeFormat();")
    step("the page's last look, as the shell gets it", js="console.log('SHELL\\u001f' + page.whoIs + page.sameOnly);", is_="typeof page.sameOnly === 'string'")

    # 5 a plan that never comes
    step("endless: asked", sh=NEW + listed(a, b) + stick(a, "11 AAA 16") + HOLD, js="page.planLimit = 1500; " + OPEN % "sdb", want=["took too long"], never=["Type sdb to confirm", "Erase and format sdb"], is_="page.plan !== null && !page.plan.eligible")
    step("endless: an answer after that changes nothing", sh=FREE + "sleep 1; ", want=["took too long"], never=["Type sdb to confirm"], least=8)
    step("endless: asked again it answers", js="page.planLimit = 30000; page.closeFormat(); " + OPEN % "sdb", want=["sdb1 holds Letters"], is_=READY % ("sdb", "sdb"))
    step("endless: the name is typed", js="page.fmtConfirm = 'sdb';", want=["Cannot be undone"], is_="page.confirmMatches")
    step("endless: while it is asked once more there is no Erase", sh=HOLD, js="page.reload();", never=["Cannot be undone"], is_="page.plan !== null && page.fmtConfirm === 'sdb'")
    step("endless: and none goes by hand", sh=MARK % "HAND", js="page.runFormat();", is_="!page.fmtRunning", least=8)
    step("endless: the answer is there, and so is Erase", sh=MARK % "END" + FREE, want=["Cannot be undone"], is_="page.confirmMatches")


def main():
    tree = RUN / "tree"
    tree.mkdir()
    subprocess.run("tar --exclude=.git --exclude=.claude --exclude='*.bak*' -cf - . | tar -C '%s' -xf -" % tree, shell=True, cwd=QS, check=True)
    (tree / R.PROBE).write_text(R.PROBE_QML)
    (tree / "settings-io.py").write_text("raise SystemExit('stand-in: the real helper is not here')\n")         # whatever goes wrong, there is nothing to format with
    home, bins = H.stand_ins(RUN)
    (RUN / "keep").mkdir()
    D.mkdir()
    (D / "calls").write_text("")
    (RUN / "now").write_text("good\n")
    for name, text in (("python3", PYTHON), ("lsblk", LSBLK)):
        (bins / name).write_text(text % D)
        (bins / name).chmod(0o755)
    ok(all(shutil.which(t, path=str(bins) + ":/usr/bin") == str(bins / t) for t in ("python3", "lsblk", "gdbus", "udisksctl", "busctl", "sudo", "pkexec")), "every tool that could touch a drive is a stand-in")
    story()
    r = RUN / "x"
    r.mkdir()
    r.chmod(0o700)
    env = {"LANG": "en_US.UTF-8", "QML_XHR_ALLOW_FILE_READ": "1", "PATH": str(bins) + ":/usr/bin", "HOME": str(home), "XDG_RUNTIME_DIR": str(r), "PYTHONDONTWRITEBYTECODE": "1",
           "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/t0260-bus", "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent/t0260-bus",
           "WLR_BACKENDS": "headless", "WLR_LIBINPUT_NO_DEVICES": "1", "WLR_RENDERER": "pixman", "NYXUS_LOOK": "ice", "QT_QPA_PLATFORM": "wayland", "NYXUS_BIN_DIR": str(bins), "T_STEPS": json.dumps(R.STEPS)}
    lockp = pathlib.Path(os.environ.get("NYX_HEAVY_LOCK", str(pathlib.Path.home() / ".nyx-test" / "heavy.lock")))
    lockp.parent.mkdir(parents=True, exist_ok=True)
    with open(lockp, "w") as lk:
        fcntl.flock(lk, fcntl.LOCK_EX)
        p = subprocess.run(["timeout", "-k", "5", os.environ.get("T0260_LIMIT", "170"), H.real("cage"), "--", H.real("qs"), "-p", str(tree / R.PROBE)], env=env, capture_output=True, text=True)
    log = p.stdout + p.stderr
    if os.environ.get("T0260_KEEP"):
        pathlib.Path(os.environ["T0260_KEEP"]).write_text(log + "\n" + (D / "calls").read_text())
    got = {}
    for line in log.splitlines():
        if "SHOWN\u001f" in line:
            f = line.split("\u001f")
            got[int(f[1])] = f[2:]
    ok(bool(got), "a window was drawn and the page spoke", log[-900:])
    for i, s in enumerate(R.STEPS):
        f = got.get(i)
        text = "\n".join(f[2:]) if f else ""
        ok(bool(f) and f[0] == "1", s["name"], "no look was taken" if not f else "missing: %s · wrongly there: %s · %s is %s" % ([w for w in s["want"] if w not in text], [w for w in s["never"] if w in text], s["is"] or "-", f[1]))
    ok("ALLDONE" in log, "all %d looks were taken" % len(R.STEPS))
    broke = [ln for ln in log.splitlines() if "SetPageDrives" in ln and ("Error" in ln or "WARN" in ln)]
    ok(not broke, "the page tripped over nothing", "\n         ".join(broke[:6]))
    calls = (D / "calls").read_text().splitlines()

    def between(mark):
        i = calls.index("MARK " + mark) if "MARK " + mark in calls else len(calls)
        return [c for c in calls[i:i + 1 + (calls[i:] + ["MARK END"]).index("MARK END")] if c.startswith("ERASE")] if i < len(calls) else None
    for what in ("another make", "its twin", "one that cannot be told"):
        ok(between("SWAP " + what) == [], "swapped, %s: the format was not started" % what, str(between("SWAP " + what)))
    for what in ("hangs", "fails"):
        ok(between("AFTER " + what) == [], "afterwards, the identity %s: no second format was started" % what, str(between("AFTER " + what)))
    look = next((ln.split("SHELL\u001f", 1)[1] for ln in log.splitlines() if "SHELL\u001f" in ln), None)
    for now, then, goes in (("", "", False), ("", "11 AAA", False), ("11 AAA", "", False), ("12 AAA", "11 AAA", False), ("   ", "", False), ("   ", "   ", False), (" AAA 16", "AAA 16", True), ("11 AAA", "11 AAA", True)):
        (D / "who-sdz").write_text(now + "\n" if now else "")
        p = subprocess.run(["/bin/sh", "-c", look, "sh", "/dev/sdz", then, "-", "disk-format", "/dev/sdz"], env={"PATH": str(bins) + ":/usr/bin"}, capture_output=True, text=True) if look else None
        ok(p is not None and ("stand-in: nothing was erased" in p.stdout) == goes and ('"changed":true' in p.stdout) != goes, "the last look, %r against %r: %s" % (now, then, "the same drive" if goes else "refused"), p.stdout + p.stderr if p else "the page has none")
    for what, _ in SAME:
        ok(between(what) == ["ERASE disk-format /dev/sdb exfat MY STICK sdb"], "%s: the format was started once, for it" % what, str(between(what)))
    ok(between("HAND") == [], "endless: no format was started while the plan was asked for", str(between("HAND")))
    print("test_t0260_drives_plan: " + ("PASS" if not H.BAD else "FAIL %d" % len(H.BAD)))
    return 1 if H.BAD else 0


if __name__ == "__main__":
    try:
        rc = main()
    finally:
        if D.is_dir():                              # whatever is still held back is let go
            for n in range(1, 40):
                (D / ("free-%d" % n)).touch()
        shutil.rmtree(RUN, ignore_errors=True)
    sys.exit(rc)
