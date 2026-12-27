#!/usr/bin/env python3
"""T-0243 group 3: ten Settings pages loaded for real, judged by the TEXT THEY SHOW.

Every tool the pages ask is a stand-in. Each page goes through three states in one window:
  dead   from the first moment, every tool fails and every kept file is unreadable
  good   the tools answer, and the page is shown again: it has to recover by itself
  lost   the tools fail once more: what was right a moment ago must not stand there as if it still were
A page passes a state when the honest words are on it and none of the false ones is ("Nothing is waiting", "0",
"No app has used the microphone yet" ...). No window drawn is a FAIL, never a pass or a skip.
Usage: python3 -I -B tests/test_t0243_pages3_shown.py [the quickshell folder]
"""
import fcntl, json, os, pathlib, re, shutil, subprocess, sys, tempfile, time

QS = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else pathlib.Path(__file__).resolve().parents[1]).resolve()
BASE = pathlib.Path(os.environ.get("NYX_TEST_TMP", pathlib.Path.home() / ".nyx-test" / "tmp"))
BASE.mkdir(parents=True, exist_ok=True)
RUN = pathlib.Path(tempfile.mkdtemp(prefix="t0243-", dir=BASE))
PROBE = "qs-probe-t0243.qml"
NOW = time.time()
G = 10 ** 9
REAL = object()

PROBE_QML = r"""import Quickshell
import Quickshell.Io
import QtQuick
ShellRoot {
    id: root
    property var steps: JSON.parse(Quickshell.env("T_STEPS"))
    property int at: -1
    property int waited: 0
    property int calm: 0
    function walk(it, out) {
        if (!it || it.visible === false || it.opacity === 0) return;
        if (typeof it.text === "string" && it.text !== "") out.push(it.text);
        for (var i = 0; i < it.children.length; ++i) walk(it.children[i], out);
    }
    function next() {
        root.at++;
        if (root.at >= root.steps.length) { console.log("ALLDONE"); Qt.quit(); return; }
        mode.command = ["cp", Quickshell.env("T_DIR") + "/" + root.steps[root.at].mode, Quickshell.env("T_DIR") + "/now"];
        mode.running = true;
    }
    Process {
        id: mode
        onExited: {
            var s = root.steps[root.at];
            root.waited = 0; root.calm = 0;
            if (s.fresh) ld.setSource(Qt.resolvedUrl(s.page), {});
            else if (ld.item) ld.item.reshown();
            look.restart();
        }
    }
    Timer {
        id: look
        interval: 500; repeat: true
        onTriggered: {
            root.waited++;
            var s = root.steps[root.at], out = [];
            if (ld.status === Loader.Ready) root.walk(ld.item, out);
            var all = out.join("\n");
            var right = out.length > 0 && s.want.every(function (w) { return all.indexOf(w) >= 0; }) && s.never.every(function (w) { return all.indexOf(w) < 0; });
            // the words have to stay: three looks in a row, or the time is up and what is there is judged as it is
            root.calm = right ? root.calm + 1 : 0;
            if (root.calm < 3 && root.waited < 50 && ld.status !== Loader.Error) return;
            look.stop();
            console.log("SHOWN\u001f" + s.page + "\u001f" + s.mode + "\u001f" + out.join("\u001f").replace(/\n/g, " "));
            root.next();
        }
    }
    FloatingWindow {
        visible: true; implicitWidth: 1100; implicitHeight: 2600
        Loader { id: ld; width: 1100; height: 2600 }
    }
    Timer { interval: 700; running: true; onTriggered: root.next() }
}
"""


def real(tool):
    """The program itself: under scripts/run-tests.sh the first `qs` and `cage` on PATH only print TRIPWIRE. This window is sealed, so it takes the real ones."""
    for d in os.environ.get("PATH", "/usr/bin").split(os.pathsep) + ["/usr/bin"]:
        p = os.path.join(d or ".", tool)
        try:
            if os.path.isfile(p) and os.access(p, os.X_OK) and b"TRIPWIRE" not in open(p, "rb").read(256):
                return p
        except OSError:
            pass
    return tool


def iso(days=0.0, hours=0.0):
    return time.strftime("%Y-%m-%dT%H:%M:%S", time.localtime(NOW - days * 86400 - hours * 3600))


def answers():
    """What each stand-in prints when all is well: {tool: [(words in its call, text)]}, the first match answers."""
    vol = lambda n, label, size, mnt, used, **k: dict({"name": n, "path": "/dev/" + n, "label": label, "partlabel": None, "fstype": "ext4", "size": size, "mountpoint": mnt,
        "mountpoints": [mnt], "type": "part", "rm": False, "hotplug": False, "ro": False, "tran": None, "vendor": None, "model": None, "uuid": "u" + n, "fssize": size, "fsused": used}, **k)
    disk = lambda n, model, size, kid, **k: dict(vol(n, None, size, None, None, type="disk", model=model, children=[kid], fstype=None), **k)
    lsblk = {"blockdevices": [disk("nvme0n1", "Fast SSD", 1000 * G, vol("nvme0n1p1", "system", 999 * G, "/", 600 * G), tran="nvme"),
                              disk("sda", "Portable", 2000 * G, vol("sda1", "Desk", 2000 * G, "/run/media/u/Desk", 500 * G, rm=True, hotplug=True), tran="usb", rm=True, hotplug=True)]}
    seen = {"mic": {"Chatter": {"first": int(NOW - 9e5), "last": int(NOW - 9e3), "count": 12, "ids": ["chatter"]}}, "camera": {}, "screen": {}}
    guard = {"config": {k: {"deny": []} for k in ("mic", "camera", "screen")}, "config_path": "x", "running": True, "streams": [], "stream_error": "", "seen": seen, "events": [], "flatpak": []}
    check = lambda n, d: {"level": "ok", "name": n, "detail": d, "fix": "", "if_ignored": "", "service": False}
    unit = {"name": "stand-in.service", "kind": "service", "purpose": "A stand-in", "active": "active", "sub": "running", "enabled": "enabled", "pid": 9, "restarts": 0, "rss_kb": 9000, "cpu_pct": 0.1, "next": "", "switchable": False, "source": "user-unit"}
    run = {"when": iso(1), "ok": True, "files": 9, "bytes": 2 * G, "targets": ["Desk"]}
    back = {"targets": [{"name": "Desk", "label": "Desk", "path": "/run/media/u/Desk", "reachable": True, "fstype": "ext4", "mode": "snapshot", "why": ""}], "last_run": run, "runs": [run],
            "days": [{"day": iso(1)[:10], "runs": 1, "done": 1, "failed": 0, "bytes": 2 * G, "ok": True}], "schedule": {"enabled": True, "active": True, "next": ""}, "undo": None}
    app = {"source": "pacman", "repo": "extra", "id": "standin", "name": "standin", "pkgs": ["standin"], "version": "1", "summary": "A stand-in", "installed": False, "installedVersion": "", "icon": ""}
    found = {"ok": True, "query": "x", "catalog": [], "pacman": [app], "pacmanTotal": 1, "flatpak": [], "flatpakTotal": 0, "aur": [], "aurTotal": 0, "flatpakOn": True, "notes": [],
             "failed": {"pacman": False, "flatpak": False, "aur": False}, "installedError": "", "flatpakError": "", "flathubCatalog": True, "helper": "x"}
    past = {"ok": True, "flatpakError": "", "lastFullUpgrade": 0, "events": [{"ts": int(NOW - 7200), "kind": "installed", "name": "standin-new", "from": "", "to": "1-1", "source": "pacman"}]}
    heard = {"ok": True, "none": False, "total": 1, "since": int(NOW - 7200), "sinceDays": 0, "days": [{"dom": 1 + i, "n": int(i == 13), "secs": 200 * int(i == 13)} for i in range(14)],
             "rows": [{"t": int(NOW - 7200), "title": "Stand-in Song", "artist": "Nobody", "secs": 200}]}
    curve = {"enabled": True, "preset": "Stand-in Curve", "bands": [0] * 10, "labels": [str(i) for i in range(10)]}        # T-0272: the page asks these two as well
    songs = {"ok": True, "state": "ready", "folders": [{"path": "/home/u/Music", "there": True, "songs": 1, "bytes": 1}], "names": {"state": "ready", "artists": 1, "withGenre": 0}}
    return {
        "lsblk": [("", json.dumps(lsblk))],
        "nyxus-permguard": [("", json.dumps(guard))], "pw-dump": [("", "[]")], "flatpak": [("", "")],
        "nyxus-doctor": [("", json.dumps({"summary": {"ok": 2, "warn": 0, "fail": 0}, "checks": [check("pipewire", "sound server answers"), check("disk /", "200.0 GiB free (27%) on /")]}))],
        "nyxus-status": [("", json.dumps({"units": [unit], "processes": []}))],
        "nyxus-hardware-checklist": [("", json.dumps({"summary": {"ok": 1, "warn": 0, "fail": 0}, "checks": [check("audio", "2 outputs")]}))],
        "nyxus-diagnostic-bundle": [("", json.dumps({"includes": [], "redactions": [], "excludes": []}))],
        "lpstat": [("-r", "scheduler is running"), ("-W completed", ""), ("-d", "no system default destination"), ("-l -p", "printer Desk_Laser is idle.\n\tDescription: Desk Laser"),
                   ("-v", "device for Desk_Laser: ipp://192.0.2.7/ipp/print"), ("-a", "Desk_Laser accepting requests since today"), ("-p", "printer Desk_Laser is idle.  enabled since today"), ("-o", "")],
        "lpinfo": [("", "")], "lpoptions": [("", "copies=1 media=na_letter_8.5x11in sides=one-sided")], "ipptool": [("", "")],
        "nyxus-backup": [("status", json.dumps(back)), ("list", json.dumps({"source": "Desk", "sets": {}, "others": [], "own_missing": False}))],
        "nyxus-undo": [("", json.dumps({"ok": True, "refusal": ""}))],
        "nyxus-restic-backup": [("", json.dumps({"ok": True, "configured": False, "restic": True, "runs": [], "excludes": []}))],
        "python3": [("vitals-io.py", REAL), ("disks-list", REAL), ("store-io.py search", json.dumps(found)), ("store-io.py history", json.dumps(past)), ("media-io.py eq-get", json.dumps(curve)), ("media-io.py library", json.dumps(songs)), ("media-io.py", json.dumps(heard)),
                    ("weather-io.py", json.dumps({"ok": True, "units": "metric", "here": {"on": False, "allowed": None, "active": False, "name": "", "admin": "", "source": "", "at": ""}})),
                    ("snapshots-list", json.dumps({"ok": True, "readable": True, "grubBtrfs": True, "latest": 7, "snapshots": []})), ("", json.dumps({"ok": True}))],
    }


# nothing real may answer, and nothing may be changed: these fail in every state
NEVER_ANSWER = ("pkexec", "sudo", "systemctl", "udisksctl", "snapper", "restic", "lpadmin", "lp", "cancel", "cupsenable", "cupsdisable", "cupsaccept", "pacman", "yay", "paru",
                "nmcli", "bluetoothctl", "busctl", "gdbus", "dbus-send", "notify-send", "playerctl", "wpctl", "pactl", "pw-cli", "hyprctl", "xdg-open", "fwupdmgr", "smartctl", "nvidia-smi", "sensors")

# page: (dead: has to be there, must not be there), (good: …), (lost: …)
PAGES = {
    "SetPageStoreSearch.qml": ((["What was installed could not be read"], ["Nothing was installed"]), (["standin-new"], ["could not be read"]), (["What was installed could not be read"], ["standin-new"])),
    "SetPageCalculator.qml": ((["The tape could not be read"], ["Nothing on the tape", "0 sums"]), (["12 + 30"], ["could not be read"]), (["The tape could not be read"], ["12 + 30"])),
    "SetPageMedia.qml": ((["The listening history could not be read"], ["Nothing heard yet"]), (["Stand-in Song"], ["could not be read"]), (["The listening history could not be read"], ["Nothing heard yet", "Stand-in Song"])),
    "SetPageWeather.qml": ((["The saved units could not be read", "Not known"], []), ([], ["The saved units could not be read"]), (["The saved units could not be read", "Not known"], [])),
    "SetPageBackup.qml": ((["Which backup drives are set up is not known", "Whether a backup runs every day is not known"], ["No backup drive chosen yet", "No backup drive set up yet"]),
                          (["Desk"], ["is not known"]), (["Which backup drives are set up is not known"], ["No backup drive chosen yet", "Ready"])),
    "SetPagePrinters.qml": ((["The printing service is not available", "What is waiting is not known"], ["Nothing is waiting", "No printer is set up yet", "Nothing new found"]),
                            (["Desk Laser", "Nothing is waiting"], ["is not known"]), (["Which printers are set up is not known", "What is waiting is not known"], ["Nothing is waiting", "No printer is set up yet", "404", "Cancel"])),
    "SetPagePermissions.qml": ((["Permissions cannot be read", "Which apps have used the microphone is not known", "Which apps have used the camera is not known"], ["No app has used the microphone yet", "No app has used the camera yet"]),
                               (["Chatter"], ["is not known"]), (["Permissions cannot be read", "Which apps have used the microphone is not known"], ["No app has used the microphone yet", "Chatter"])),
    # the processor, memory and disk tiles too: the page has to ask for the meter itself, nothing else runs here that does
    "SetPageHealth.qml": ((["The check gave no answer", "the service list did not answer"], ["In good health", "all passing", "Checking…"]), (["sound server answers", "In good health", "A stand-in", "in use", "200.0 GiB free on / · "], ["Reading…", "did not answer", "27%"]),
                          (["The check gave no answer"], ["In good health", "sound server answers", "Checking…"])),
    "SetPageDrives.qml": ((["Drives cannot be read", "Could not read the drives"], ["No disks", "0 disks", "0 drives"]), (["Desk"], ["cannot be read", "Could not read"]), (["Drives cannot be read", "Could not read the drives"], ["Eject", "Format…"])),
    "SetPageUsb.qml": ((["could not be read", "Not known"], ["Nothing plugged in", "none right now", "Looking at what is plugged in"]), (["Desk"], ["Not known"]), (["could not be read", "Not known"], ["Eject", "1 removable drive found"])),
}


def stand_ins(d):
    good = answers()
    (d / "fix").mkdir()
    for m in ("dead", "good", "lost"):
        (d / m).write_text(m + "\n")
    shutil.copy(d / "dead", d / "now")
    home = d / "home"
    kept = {".local/state/nyxus/calculator.json": json.dumps({"v": 1, "tape": TAPE}), ".cache/nyxus/forecast.json": json.dumps({"v": 1, "ok": False, "empty": True, "at": int(NOW)}),
            ".local/state/nyxus/permguard.json": json.dumps({"seen": {}, "events": []})}
    bins = d / "bin"
    bins.mkdir()
    files = "".join('case "$m" in good) cp "%s/fix/%d" "%s";; *) echo "{damaged" > "%s";; esac\n' % (d, i, home / rel, home / rel) for i, rel in enumerate(kept))
    for i, text in enumerate(kept.values()):
        (d / "fix" / str(i)).write_text(text)
    # the switch of state goes through `cp`, so the kept files change with it, before the page looks
    (bins / "cp").write_text('#!/bin/sh\n/usr/bin/cp "$@"\nm=$(cat "%s/now")\n%s' % (d, files.replace("cp ", "/usr/bin/cp ")))
    for tool in NEVER_ANSWER:
        (bins / tool).write_text('#!/bin/sh\necho "%s $*" >> "%s/refused"\nexit 1\n' % (tool, d))
    for tool, cases in good.items():
        body = ""
        for i, (words, text) in enumerate(cases):
            if text is REAL:                 # only read: the shell's meter (/proc) and the disk list (from the stand-in lsblk)
                body += '*"%s"*) exec /usr/bin/python3 "$@";;\n' % words
                continue
            f = d / "fix" / ("%s-%d" % (tool, i))
            f.write_text(text + ("\n" if text else ""))
            body += '*"%s"*) cat "%s"; exit 0;;\n' % (words, f)
        (bins / tool).write_text('#!/bin/sh\ncase "$(cat "%s/now")" in\ngood) case "$*" in\n%sesac;;\n# the second failure is the sly kind: exit 0 and something that is not an answer\nlost) echo "<html>404</html>"; exit 0;;\nesac\necho "stand-in failure" >&2\nexit 1\n' % (d, body))
    for f in bins.iterdir():
        f.chmod(0o755)
    for rel in kept:
        (home / rel).parent.mkdir(parents=True, exist_ok=True)
        (home / rel).write_text("{damaged")
    (home / ".config" / "nyxus").mkdir(parents=True)
    (home / ".config" / "nyxus" / "settings.json").write_text('{"schema_version":5,"look_set":"ice"}')
    return home, bins


TAPE = [{"expr": "12 + 30", "result": "42", "raw": "42", "at": int(NOW * 1000) - 3600000}]

BAD = []


def ok(cond, what, more=""):
    print(("  ok   " if cond else "  FAIL ") + what + ("" if cond or not more else "\n         " + more))
    if not cond:
        BAD.append(what)


def main():
    tree = RUN / "tree"
    tree.mkdir()
    subprocess.run("tar --exclude=.git --exclude=.claude --exclude='*.bak*' -cf - . | tar -C '%s' -xf -" % tree, shell=True, cwd=QS, check=True)
    (tree / PROBE).write_text(PROBE_QML)
    home, bins = stand_ins(RUN)
    r = RUN / "x"
    r.mkdir()
    r.chmod(0o700)
    steps = [{"page": p, "mode": m, "fresh": m == "dead", "want": w, "never": n} for p, states in PAGES.items() for m, (w, n) in zip(("dead", "good", "lost"), states)]
    env = {"LANG": "C.UTF-8", "QML_XHR_ALLOW_FILE_READ": "1", "PATH": str(bins) + ":/usr/bin", "HOME": str(home), "XDG_RUNTIME_DIR": str(r), "PYTHONDONTWRITEBYTECODE": "1",
           "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/t0243-bus", "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent/t0243-bus",
           "WLR_BACKENDS": "headless", "WLR_LIBINPUT_NO_DEVICES": "1", "WLR_RENDERER": "pixman", "NYXUS_LOOK": "ice", "QT_QPA_PLATFORM": "wayland",
           "NYXUS_BIN_DIR": str(bins), "T_DIR": str(RUN), "T_STEPS": json.dumps(steps)}
    lockp = pathlib.Path(os.environ.get("NYX_HEAVY_LOCK", str(pathlib.Path.home() / ".nyx-test" / "heavy.lock")))
    lockp.parent.mkdir(parents=True, exist_ok=True)      # the runner's scratch HOME has no such folder
    with open(lockp, "w") as lk:
        fcntl.flock(lk, fcntl.LOCK_EX)
        p = subprocess.run(["timeout", "-k", "5", "900", real("cage"), "--", real("qs"), "-p", str(tree / PROBE)], env=env, capture_output=True, text=True)
    log = p.stdout + p.stderr
    shown = {}
    for line in log.splitlines():
        if "SHOWN\u001f" in line:
            f = line.split("\u001f")
            shown[(f[1], f[2])] = f[3:]
    if os.environ.get("T0243_KEEP"):
        pathlib.Path(os.environ["T0243_KEEP"]).write_text(log)
    ok(bool(shown), "a window was drawn and the pages spoke", log[-600:])
    for s in steps:
        got = shown.get((s["page"], s["mode"]))
        name = "%s, %s" % (s["page"][7:-4], {"dead": "nothing answers", "good": "the answers are back", "lost": "good, then lost again"}[s["mode"]])
        ok(bool(got), name + ": the page is up and shows text")
        text = "\n".join(got or [])
        lack = [w for w in s["want"] if w not in text]
        lies = [w for w in s["never"] if w in text]
        if got:
            ok(not lack and not lies, name + ": what is shown is what is known", "missing: %s · wrongly there: %s" % (lack, lies))
    health = shown.get(("SetPageHealth.qml", "good")) or []
    row = [re.search(r"GiB free on / · (\d+)% full", t) for t in health]
    row = [m.group(1) for m in row if m]
    tile = [health[i + 1] for i, t in enumerate(health[:-1]) if t == "Disk"]
    ok(len(row) > 0 and set(row) == set(tile[:1]), "Health: the disk is as full in its row as in the overview", "row %s, overview %s" % (row, tile))
    ok("ALLDONE" in log, "all %d looks were taken" % len(steps))
    print("test_t0243_pages3_shown: " + ("PASS" if not BAD else "FAIL %d" % len(BAD)))
    return 1 if BAD else 0


if __name__ == "__main__":
    try:
        rc = main()
    finally:
        shutil.rmtree(RUN, ignore_errors=True)
    sys.exit(rc)
