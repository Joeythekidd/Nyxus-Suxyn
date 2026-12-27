#!/usr/bin/env python3
"""T-0115: four Wave 2 pieces of everyday craft.

  W2-18  clipboard: Pause lasts across logins; previews go with their entry; Super+V and the emoji picker put things into
         the window you were in, and the emoji leaves the clipboard as it was. The real clip-io.py and login lines.
  W2-20  printers and scanners: remove, choose a driver, one row for each device. The real SetPagePrinters.qml.
  W2-25  who changed that: the settings history, its undo across a restart, what it refuses, and that only the main shell
         keeps it: beside the Clipboard app, from the supervisor's safe copy, and not when it was turned off meanwhile.
         The real SettingsStore.qml and Clipboard.qml.
  W2-28  what changed before it broke: the ranking, the ways back that are offered and those that are not, and the
         commands behind the buttons. The real condition-io.py and Condition.qml.

Everything runs in throwaway homes on sealed PATHs with stand-ins (cliphist, wl-copy, hyprctl, lpinfo, python3 ...): no
session or system bus, no real clipboard, printer, package manager or password prompt. The bench is the one of
test_audit_pack_data_safety.py.

Run: python3 -I -B tests/test_wave2_unlocked_craft.py     (exit 0 = PASS; under a minute)
"""
import concurrent.futures, contextlib, hashlib, importlib.util, json, os, pathlib, re, shutil, socket, subprocess, sys, tempfile, time, traceback
from datetime import datetime, timedelta

HERE = pathlib.Path(__file__).resolve().parent
REPO, QS = HERE.parent, HERE.parent / "quickshell"


def load(path, name):
    spec = importlib.util.spec_from_file_location(name, path)
    m = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(m)
    return m


B = load(HERE / "test_audit_pack_data_safety.py", "t90_bench")
PLAN_END = [100, "Qt.quit();"]


def plan(*steps):
    return "property var plan: [ %s ]" % ", ".join("[%s, function () { %s }]" % (when, do) for when, do in (*steps, PLAN_END))


# ── W2-18 ───────────────────────────────────────────────────────────────────
WL_COPY = '''case "$*" in *--foreground*) cat > "$W/clip"; echo "x wl_data_source#1.send(a, fd 5)" >&2
  n=0; while [ $n -lt 80 ]; do [ -e "$W/pasted" ] && { rm "$W/pasted"; echo "x wl_data_source#1.send(a, fd 5)" >&2; }; sleep 0.05; n=$((n+1)); done;;
*) cat > "$W/clip";; esac'''
WL_PASTE = 'case "$*" in *--list-types*) cat "$W/types";; *) cat "$W/clip";; esac'
HYPRCTL = '''case "$*" in *activewindow) if [[ $* == *sendshortcut* ]]; then
    if [ -n "$NOKEYS" ]; then echo "key not found"; elif [ -n "$NOV" ] && [[ $* == *,V,* ]]; then echo "key not found"
    else [ -n "$DEAF" ] || touch "$W/pasted"; cp "$W/clip" "$W/got"; echo ok; fi
  elif [ -n "$DESK" ]; then echo "{}"; else echo '{"address":"0x1","class":"'"${CLS:-firefox}"'"}'; fi;;
*layers*) echo "{}";; esac'''
CLIPHIST = '''case "$1" in list) [ -n "$CHDEAD" ] && exit 1; cat "$W/list";; decode) read -r x; printf 'entry %s' "${x%%$'\\t'*}";;
delete) read -r x; grep -v "^${x%%$'\\t'*}"$'\\t' "$W/list" > "$W/l2"; mv "$W/l2" "$W/list";; wipe) [ -n "$CHDEAD" ] && exit 1; : > "$W/list";; esac'''


def part_clip(P):
    def desk(w):
        for name, body in (("wl-copy", WL_COPY), ("wl-paste", WL_PASTE), ("hyprctl", HYPRCTL), ("cliphist", CLIPHIST)):
            B.stub(w, name, body)
        B.stub(w, "nyxus-clipboard", 'case "$1" in watch) touch "$W/on";; stop) [ -n "$STUCK" ] || rm -f "$W/on";; status) [ -e "$W/on" ] && echo running || echo stopped;; esac')
        B.link(w, "bash", "cat", "cp", "touch", "rm", "grep", "mv", "sleep", "sh")
        (w / "list").write_text("3\tthree\n2\ttwo\n1\tone\n")
        (w / "types").write_text("text/plain;charset=utf-8\n")
        (w / "clip").write_text("old")
        (w / "on").touch()

    def io(w, *a, **more):
        r = subprocess.run([sys.executable, "-B", str(QS / "clip-io.py"), *a], env=B.env(w, W=w, **more), capture_output=True, text=True, timeout=30)
        return r.returncode, B.last_json(r.stdout)

    with B.room("clip") as w:
        desk(w)
        mark = w / "h/.local/state/nyxus/clipboard-paused"
        rc, j = io(w, "recording", "off")
        P.ok(rc == 0 and j.get("paused") and not j.get("recording") and mark.exists(), "Pause: the watcher is stopped and it is written down", j)
        # the login lines themselves
        lines = re.findall(r"^exec-once = sh -c '(.*nyxus-clipboard watch-\w+)'$", (REPO / "hypr/conf.d/nyxus-services.conf").read_text(), re.M)
        P.ok(len(lines) == 2, "both login lines were found", lines)

        def login(**more):
            (w / "calls").write_text("")
            for ln in lines:
                subprocess.run([B.real("sh"), "-c", ln], env=B.env(w, W=w, **more), timeout=10)
            return [c for c in B.calls(w, "nyxus-clipboard") if "watch-" in c]
        P.ok(login() == [], "paused: the next login starts no watcher", B.calls(w))
        rc, j = io(w, "recording", "on")
        P.ok(rc == 0 and j.get("recording") and not j.get("paused") and not mark.exists(), "Resume: it runs again and the mark is gone", j)
        P.ok(len(login()) == 2, "not paused: the next login starts both", B.calls(w))
        rc, j = io(w, "recording", "off", STUCK=1)
        P.ok(rc == 1 and j.get("ok") is False and j.get("recording") and mark.exists(), "a watcher that does not stop is told, exit 1; Pause still holds from the next login", j)
        mark.unlink()
        mark.parent.chmod(0o500)
        rc, j = io(w, "recording", "off")
        P.ok(rc == 1 and (w / "on").exists() and "could not be saved" in j.get("error", ""), "a Pause that can not be written down changes nothing and says so", j)
        mark.parent.chmod(0o700)

    with B.room("prev") as w:
        desk(w)
        listed = io(w, "list")[1]
        P.ok(listed.get("ok") is not False, "the history is listed", listed)
        m = subprocess.run([sys.executable, "-B", "-c", "import importlib.util as u,sys\ns=u.spec_from_file_location('c',sys.argv[1]);m=u.module_from_spec(s);s.loader.exec_module(m);print(m.PREV_DIR)",
                            str(QS / "clip-io.py")], env=B.env(w), capture_output=True, text=True).stdout.strip()
        prev = pathlib.Path(m)
        prev.mkdir(parents=True, exist_ok=True)
        for n in ("1.png", "2.jpeg", "9.png", "notes.txt"):
            (prev / n).write_bytes(b"x")
        left = lambda: sorted(p.name for p in prev.iterdir() if p.is_file())
        io(w, "list", CHDEAD=1)
        P.ok({"1.png", "2.jpeg", "9.png"} <= set(left()), "no answer from cliphist is not an empty history: no preview is removed", left())
        io(w, "list")
        P.ok("9.png" not in left() and {"1.png", "2.jpeg", "notes.txt"} <= set(left()), "a preview whose entry is gone goes; the others and other files stay", left())
        rc, j = io(w, "delete", "2")
        P.ok(rc == 0 and "2.jpeg" not in left() and "1.png" in left(), "Delete takes the entry's preview with it", left())
        (prev / "9.png").write_bytes(b"x")
        rc, j = io(w, "prune")
        P.ok(rc == 0 and "9.png" not in left() and "1.png" in left() and io(w, "prune", CHDEAD=1)[0] == 1, "prune, for the side panel's Delete, does the same", (rc, j, left()))
        rc, j = io(w, "clear", CHDEAD=1)
        P.ok(rc == 1 and "1.png" in left(), "a Clear that fails: exit 1, nothing removed", (rc, j, left()))
        rc, j = io(w, "clear")
        P.ok(rc == 0 and "1.png" not in left() and "notes.txt" in left(), "Clear takes all previews with it", left())

    keys = lambda w: [c for c in B.calls(w, "hyprctl") if "sendshortcut" in c]
    with B.room("paste") as w:
        desk(w)
        for what, more, want, sent, done in (
                ("a window", {}, 0, ["CTRL\\,V"], True), ("a terminal", {"CLS": "com.mitchellh.ghostty"}, 0, ["CTRL\\ SHIFT\\,V"], True),
                ("a layout without V", {"NOV": 1}, 0, ["CTRL\\,V", "CTRL\\,code:55"], True), ("no window", {"DESK": 1}, 0, [], False),
                ("a window that takes no keys", {"NOKEYS": 1}, 1, ["CTRL\\,V", "CTRL\\,code:55"], False)):
            (w / "calls").write_text("")
            rc, j = io(w, "paste", "2", **more)
            ks = keys(w)
            P.ok(rc == want and j.get("pasted") is done and len(ks) == len(sent) and all(a in b for a, b in zip(sent, ks)) and (w / "clip").read_text() == "entry 2",
                 "Paste into %s: copied, keys %s, exit %d" % (what, sent or "none", want), (rc, j, ks))

        def insert(**more):
            (w / "clip").write_text("old")
            (w / "got").unlink(missing_ok=True)
            rc, j = io(w, "insert", "\N{GRINNING FACE}", **more)
            return rc, j, (w / "got").read_text() if (w / "got").exists() else None, (w / "clip").read_text()
        r = insert()
        P.ok(r[0] == 0 and r[2] == "\N{GRINNING FACE}" and r[3] == "old" and r[1].get("restored"), "an emoji is pasted and the old clipboard is back", r)
        (w / "types").write_text("text/plain\nx-kde-passwordManagerHint\n")
        r = insert()
        P.ok(r[0] == 0 and r[3] == "\N{GRINNING FACE}" and not r[1].get("restored"), "what a password manager copied is not put back", r)
        (w / "types").write_text("text/plain\n")
        r = insert(DEAF=1)
        P.ok(r[3] == "\N{GRINNING FACE}" and not r[1].get("restored"), "a window that has not read it yet: the emoji stays on the clipboard", r)
        r = insert(DESK=1)
        P.ok(r[0] == 1 and r[3] == "\N{GRINNING FACE}" and "Ctrl+V" in r[1].get("error", ""), "no window: exit 1, the emoji stays on the clipboard and that is said", r)
    fly = (QS / "FlyCard.qml").read_text()
    dele = fly[fly.find("| cliphist delete"):][:400]
    P.ok('"cliphist", "wipe"' not in fly and 'clipDo(["clear"]' in fly and 'clipDo(["prune"]' in dele, "the side panel's Clear and Delete take the previews with them", dele)


# ── W2-20 ───────────────────────────────────────────────────────────────────
LPINFO = r'''case "$*" in *-m*) echo "gutenprint://hp-lj/expert HP LaserJet 4000 - CUPS+Gutenprint"; echo "drv:///hp-lj.ppd HP LaserJet 4000 hpcups (recommended)";;
*) while IFS='|' read -r u c i m; do printf 'Device: uri = %s\n        class = %s\n        info = %s\n        make-and-model = %s\n        device-id = \n        location = \n' "$u" "$c" "$i" "$m"; done <<'L'
usb://HP/LaserJet%204000?serial=1|direct|HP LaserJet 4000|HP LaserJet 4000
ipps://Canon%20MF%20(USB)._ipps._tcp.local/|network|Canon MF (USB)|Canon MF
usb://Canon/MF?serial=2|direct|Canon MF|Canon MF
ipp://10.0.0.9/ipp/print|network|Office|Office
L
;; esac'''
LPSTAT = '''case "$*" in *-r*) echo "scheduler is running";; *-d*) echo "system default destination: Office";; *-v*) echo "device for Office: ipp://10.0.0.9/ipp/print";;
*-p*) echo "printer Office is idle.  enabled since today";; *-a*) echo "Office accepting requests since today";; *-e*) echo Office;; esac'''
SCAN = r"printf 'v4l:/dev/video0\tNoname\tCam\tvirtual device\nairscan:w1:HP ENVY\tWSD\tHP ENVY\tip=1\nairscan:e0:HP ENVY\teSCL\tHP ENVY\tip=1\n'"


def part_print(P):
    with B.room("print") as w:
        for n, b in (("lpinfo", LPINFO), ("lpstat", LPSTAT), ("scanimage", SCAN), ("simple-scan", ""), ("lpadmin", ""), ("systemctl", "echo active"),
                     ("lpoptions", ""), ("ipptool", ""), ("lpq", "")):
            B.stub(w, n, b)
        B.link(w, "awk", "cut", "grep", "sed", "tr", "head", "timeout", "sort", "printf")
        # T-0144: the page looks for scanners only where this session's system bus is, so this room has one: a socket
        # nobody answers. (With the bench's address, which points nowhere, the page rightly does not start scanimage.)
        bus = socket.socket(socket.AF_UNIX)
        bus.bind(str(w / "system-bus"))
        rows, log = B.qml(w, "print", """
            Item { width: 900; height: 900; SetPagePrinters { id: pg; anchors.fill: parent; title: "Printers" } }
            """ + plan(
            ["function () { return pg.candidates.length > 0 && pg.scanState !== 'looking'; }",
             """root.say("found", { cand: pg.candidates.map(function (c) { return [pg.candName(c), pg.driverless(c.uri), pg.queueName(c)]; }), scan: pg.scanners, can: pg.canScan,
                                    taken: pg.queueName({ uri: "ipp://x/ipp/print", info: "Office" }), host: pg.candName({ uri: "ipp://canon-mf.local:631/ipp/print", kind: "network", info: "" }),
                                    err: pg.plainError("lpadmin: Forbidden") });
                pg.addPrinter(pg.candidates.filter(function (c) { return !pg.driverless(c.uri); })[0]);"""],
            ["function () { return pg.driversRead; }",
             """root.say("drivers", { d: pg.drivers }); pg.addWithDriver(pg.candidates.filter(function (c) { return !pg.driverless(c.uri); })[0], pg.drivers[0]);"""],
            [900, "pg.addPrinter(pg.candidates.filter(function (c) { return pg.driverless(c.uri); })[0]);"],
            [900, 'root.say("end", {});']), DBUS_SYSTEM_BUS_ADDRESS="unix:path=%s" % (w / "system-bus"))
        bus.close()
        if not B.got_all(P, rows, ["found", "drivers", "end"], log, "the real Printers page"):
            return
        f = rows["found"]
        P.ok(f["cand"] == [["HP LaserJet 4000", False, "HP_LaserJet_4000"], ["Canon MF (USB)", True, "Canon_MF_USB"]],
             "a printer that is added is not offered; one on a cable served by ipp-usb is one row, the driverless one", f["cand"])
        P.ok(f["taken"] == "Office_2", "a second printer of the same name gets a number and does not change the first", f["taken"])
        P.ok(f["host"] == "canon-mf", "a printer without a name is called by its host, not 'print'", f["host"])
        P.ok([s["id"] for s in f["scan"]] == ["airscan:e0:HP ENVY"] and f["can"], "one scanner for each device, by its best driver, and no webcam", f["scan"])
        P.ok("administrator" in f["err"], "a refused change is said in plain words", f["err"])
        P.ok(rows["drivers"]["d"][0]["ppd"] == "drv:///hp-lj.ppd", "the recommended driver is on top", rows["drivers"])
        c = B.calls(w, "lpadmin")
        P.ok(len(c) == 2 and "-m drv:///hp-lj.ppd" in c[0] and "-m everywhere" in c[1] and "ipps://" in c[1], "Add: the chosen driver for the old one, none for the modern one", c)


# ── W2-25 ───────────────────────────────────────────────────────────────────
NOTE = '{ h: SettingsStore.history, clock: SettingsStore.value("clock_24h", null) }'
ID = """function id(k) { var h = SettingsStore.history; for (let i = h.length - 1; i >= 0; --i) if (h[i].key === k) return h[i].id; return ""; }
    property bool up: SettingsStore.loaded && SettingsStore.historyReady
    """
READY = "function () { return SettingsStore.loaded && SettingsStore.historyReady && !SettingsStore.dirty; }"


def main_shell(w, body, tree=None, pragma="", **more):
    """B.qml, but the entry is shell.qml and asks for the history with the real shell.qml's own line. -> ({step: reading}, log)"""
    entry = (tree or B.TREE["dir"]) / "shell.qml"   # a throwaway copy; one part uses it, one run at a time
    asks = "".join(re.findall(r"^ *(SettingsStore\.enableHistory\(\);)", (QS / "shell.qml").read_text(), re.M))
    entry.write_text(pragma + B.HEAD + "Item { Component.onCompleted: { %s } }\n" % asks + body + B.PLAN, encoding="utf-8")
    e = shell_env(w, **more)
    with B.SHELLS:
        r = subprocess.run([B.real("timeout"), "-k", "5", "80", B.TREE["qs"], "-p", str(entry)], env=e, capture_output=True, text=True, errors="replace")
    log = re.sub(r"\x1b\[[0-9;]*m", "", r.stdout + r.stderr)
    return {d["step"]: d for d in map(json.loads, re.findall(r"T90 (\{.*\})", log))}, log


def shell_env(w, **more):
    (w / "out").mkdir(exist_ok=True)
    B.link(w, "sh", "mv", "mkdir", "cat", "rm", "sleep", "env", "true", "bash")
    for t in ("hyprctl", "udevadm", "nyxus-brightness", "notify-send"):
        B.stub(w, t)
    return B.env(w, QT_QPA_PLATFORM="offscreen", T90_OUT=w / "out", NYXUS_LOOK_SOCK=w / "no-look.sock", NYXUS_LOOK_FILE=w / "no-look/look", **more)


@contextlib.contextmanager
def clipboard_app(w):
    """The real Clipboard.qml as its own instance, the way `nyxus-clipboard app` starts it. -> (process, its log)"""
    log = w / "clipboard.log"
    with B.SHELLS, open(log, "wb") as out:
        p = subprocess.Popen([B.TREE["qs"], "-n", "-p", str(B.TREE["dir"] / "Clipboard.qml")], env=shell_env(w), stdout=out, stderr=subprocess.STDOUT)
        try:
            for _ in range(200):
                if b"Configuration Loaded" in log.read_bytes() or p.poll() is not None:
                    break
                time.sleep(0.1)
            time.sleep(1)                               # its first look at settings.json
            yield p, log
        finally:
            p.kill()
            p.wait(10)


def part_two_shells(P):
    """VER-0265: with the Clipboard app open, the main shell's changes were stored as 'outside' and its list was overwritten."""
    with B.room("two") as w:
        conf, hist = w / "h/.config/nyxus/settings.json", w / "h/.local/state/nyxus/settings-history.json"
        hist.parent.mkdir(parents=True)
        old = {"id": "old-1", "t": int(time.time() * 1000) - 86400000, "key": "dock_x", "old": 1, "new": 2, "by": "SetPageDock", "schema": 5}
        conf.write_text(json.dumps({"schema_version": 5, "clock_24h": False, "dock_x": 2}, indent=2))
        hist.write_text(json.dumps([old]))
        with clipboard_app(w) as (app, log):
            rows, mlog = main_shell(w, ID + plan([READY, 'SettingsStore.setValue("clock_24h", true);'], [2000, 'SettingsStore.setValue("sky_level", 2);'],
                                                 [2500, 'root.say("main", { keeps: SettingsStore.historian, h: SettingsStore.history });']))
            if not B.got_all(P, rows, ["main"], mlog, "the main shell beside the Clipboard app"):
                return
            P.ok(app.poll() is None and b"Configuration Loaded" in log.read_bytes(), "the real Clipboard app was open all the time", log.read_text(errors="replace")[-900:])
            h = json.loads(hist.read_text())
            P.ok([(e["key"], e["by"], e["new"]) for e in h] == [("dock_x", "SetPageDock", 2), ("clock_24h", "shell", True), ("sky_level", "shell", 2)],
                 "two instances: the main shell's changes are kept under its own name, once each, and the older entry stays", h)
            P.ok(rows["main"]["keeps"] and rows["main"]["h"] == h, "the file is the main shell's list", rows["main"])
            # the main shell is gone, the Clipboard app is still there
            before = hist.read_bytes(), hist.stat().st_mtime_ns
            conf.write_text(json.dumps(dict(json.loads(conf.read_text()), clock_24h=False)))
            time.sleep(2.2)
            conf.write_text(json.dumps(dict(json.loads(conf.read_text()), settings_history=False)))
            time.sleep(2.2)
            P.ok(app.poll() is None and (hist.read_bytes(), hist.stat().st_mtime_ns) == before, "alone, the Clipboard app neither adds to the history nor empties it", hist.read_text()[-600:])
    asks = [str(f.relative_to(QS)) for f in sorted(QS.rglob("*.qml")) for ln in f.read_text(errors="replace").splitlines()
            if re.search(r"\benableHistory\(|\bhistorian\s*=[^=]", ln.split("//")[0]) and f.name != "SettingsStore.qml"]
    P.ok(asks == ["shell.qml"], "shell.qml asks to keep the history, once, and nothing else does", asks)


def part_safe_copy(P):
    """VER-0277: the supervisor's last-known-good copy runs from another folder, with the real tree's shell id stamped on it."""
    with B.room("lkg") as w:
        conf, hist = w / "h/.config/nyxus/settings.json", w / "h/.local/state/nyxus/settings-history.json"
        hist.parent.mkdir(parents=True)
        old = {"id": "old-1", "t": int(time.time() * 1000) - 86400000, "key": "dock_x", "old": 1, "new": 2, "by": "SetPageDock", "schema": 5}
        conf.write_text(json.dumps({"schema_version": 5, "clock_24h": False, "dock_x": 2}, indent=2))
        hist.write_text(json.dumps([old]))
        copy = w / "h/.local/state/nyxus/shell-lkg"
        shutil.copytree(B.TREE["dir"], copy)
        real_id = hashlib.md5(str(B.TREE["dir"] / "shell.qml").encode()).hexdigest()
        rows, log = main_shell(w, ID + plan([READY, 'SettingsStore.setValue("clock_24h", true);'],
                                            [1500, 'root.say("copy", { id: Quickshell.shellId, dir: Quickshell.shellDir, keeps: SettingsStore.historian, h: SettingsStore.history });']),
                               tree=copy, pragma="//@ pragma ShellId %s\n" % real_id)
        if not B.got_all(P, rows, ["copy"], log, "the safe copy of the shell"):
            return
        r, h = rows["copy"], json.loads(hist.read_text())
        P.ok(r["id"] == real_id and r["dir"] == str(copy), "it ran from the copy's folder under the real tree's shell id", r)
        P.ok(r["keeps"] and [(e["key"], e["by"], e["new"]) for e in h] == [("dock_x", "SetPageDock", 2), ("clock_24h", "shell", True)] and r["h"] == h,
             "the safe copy loads the history and adds its own changes to it", [r, h])


def part_off_while_down(P):
    """VER-0277: `settings_history` set to false while the shell was down: the next start kept the list and added an 'outside' entry."""
    old = {"id": "old-1", "t": int(time.time() * 1000) - 86400000, "key": "sky_level", "old": 1, "new": 2, "by": "SetPageSky", "schema": 5}
    for name, kept in (("a list", json.dumps([old])), ("a damaged list", '[{"key": "sky_level", "new": 2')):
        with B.room("histoff") as w:
            conf, hist = w / "h/.config/nyxus/settings.json", w / "h/.local/state/nyxus/settings-history.json"
            hist.parent.mkdir(parents=True)
            conf.write_text(json.dumps({"schema_version": 5, "settings_history": False, "sky_level": 7}))
            hist.write_text(kept)
            rows, log = main_shell(w, ID + plan([READY, 'root.say("start", %s);' % NOTE], [900, 'SettingsStore.setValue("clock_24h", true);'], [1500, 'root.say("later", %s);' % NOTE]))
            if not B.got_all(P, rows, ["start", "later"], log, "turned off while the shell was down, %s" % name):
                continue
            P.ok(rows["start"]["h"] == [] and rows["later"]["h"] == [] and json.loads(hist.read_text()) == [],
                 "turned off while the shell was down, %s: no 'outside' entry, the file is emptied, nothing more is written" % name, [rows, hist.read_text()])
            P.ok(json.loads(conf.read_text())["sky_level"] == 7 and json.loads(conf.read_text())["clock_24h"] is True, "the settings themselves are kept, %s" % name, conf.read_text())
            before = hist.stat().st_mtime_ns
            rows, log = main_shell(w, ID + plan([READY, 'root.say("next", %s);' % NOTE], [900, ""]))
            P.ok("next" in rows and hist.stat().st_mtime_ns == before, "still off at the start after that, %s: the empty file is left alone" % name, log[-600:])
    with B.room("histnull") as w:                   # null is "not set" everywhere in the store, so the history is on
        hist = w / "h/.local/state/nyxus/settings-history.json"
        hist.parent.mkdir(parents=True)
        (w / "h/.config/nyxus/settings.json").write_text(json.dumps({"schema_version": 5, "settings_history": None, "sky_level": 2}))
        hist.write_text(json.dumps([old]))
        rows, log = main_shell(w, ID + plan([READY, 'root.say("null", %s);' % NOTE], [900, ""]))
        P.ok("null" in rows and rows["null"]["h"] == [old] and json.loads(hist.read_text()) == [old], "a setting without a value is not 'off': the list stays", [rows, log[-600:]])


def part_history(P):
    with B.room("hist") as w:
        conf, hist = w / "h/.config/nyxus/settings.json", w / "h/.local/state/nyxus/settings-history.json"
        conf.write_text(json.dumps({"schema_version": 5, "mouse_speed": 3, "clock_24h": False, "ui_font_size": 11}, indent=2))
        last = lambda rows, step, key: next((e for e in reversed(rows[step]["h"]) if e["key"] == key), {})
        (w / "outside.sh").write_text("sed -i 's/\"mouse_speed\": 3/\"mouse_speed\": 9/' " + str(conf))
        rows, log = main_shell(w, ID + 'property string outside: "%s"\n' % (w / "outside.sh") + plan(
            [READY, 'SettingsStore.setValue("clock_24h", true); SettingsStore.setValues({ api_token: "s3cret", restart_note: 4, ui_font_size: 13 });'],
            [700, 'SettingsStore.setValue("sky_level", 1);'], [500, 'SettingsStore.setValue("sky_level", 2);'], [500, 'SettingsStore.setValue("dock_x", 1);'], [500, 'SettingsStore.clearValue("dock_x");'],
            [500, "Quickshell.execDetached(['sh', root.outside]);"],
            [2200, 'root.say("one", %s);' % NOTE]), PATH="%s:/usr/bin" % (w / "bin"))
        if not B.got_all(P, rows, ["one"], log, "the real SettingsStore, first start"):
            return
        e = last(rows, "one", "clock_24h")
        P.ok(e.get("old") is False and e.get("new") is True and e.get("by") == "shell", "a change is kept with old, new and the file that made it", e)
        e = last(rows, "one", "api_token")
        P.ok(e.get("hidden") and "new" not in e and "s3cret" not in hist.read_text(), "a secret-like key is noted without its value", e)
        P.ok(last(rows, "one", "restart_note") == {}, "the shell's own notes to itself are not listed")
        e = [x for x in rows["one"]["h"] if x["key"] == "sky_level"]
        P.ok(len(e) == 1 and "old" not in e[0] and e[0]["new"] == 2, "a slider that is dragged is one change", e)
        P.ok(last(rows, "one", "dock_x") == {}, "changed and changed back at once is no change", last(rows, "one", "dock_x"))
        e = last(rows, "one", "mouse_speed")
        P.ok((e.get("by"), e.get("old"), e.get("new")) == ("outside", 3, 9), "a change by something else is 'outside'", e)
        P.ok(oct(hist.stat().st_mode & 0o777) == "0o600", "the file is for its owner only", oct(hist.stat().st_mode))
        # while the shell is not running
        d = json.loads(conf.read_text())
        d["sky_level"] = 7
        conf.write_text(json.dumps(d))
        rows, log = main_shell(w, ID + plan(
            [READY, 'root.say("two", %s);' % NOTE],
            [100, """root.say("undo", { clock: SettingsStore.undoChange(root.id("clock_24h")), secret: SettingsStore.undoChange(root.id("api_token")), font: SettingsStore.undoChange(root.id("ui_font_size")),
                                        none: SettingsStore.undoChange("nope"), old: SettingsStore.undoChange(SettingsStore.history.filter(function (e) { return e.key === "sky_level"; })[0].id) });"""],
            [900, 'root.say("after", %s); SettingsStore.undoChange(root.id("sky_level")); SettingsStore.undoChange(root.id("clock_24h"));' % NOTE],
            [900, 'root.say("again", %s); SettingsStore.setValue("settings_history", false);' % NOTE], [900, 'SettingsStore.setValue("mouse_speed", 1);'],
            [900, 'root.say("off", %s);' % NOTE]))
        if not B.got_all(P, rows, ["two", "undo", "after", "again", "off"], log, "the real SettingsStore, second start"):
            return
        e = last(rows, "two", "sky_level")
        P.ok(e.get("away") and (e.get("old"), e.get("new")) == (2, 7), "a change made while the shell was not running is found at the next start", e)
        u = rows["undo"]
        P.ok(u["clock"] == "" and rows["after"]["clock"] is False and last(rows, "after", "clock_24h").get("by") == "undo", "Undo works after a restart, and is written down itself", u)
        P.ok(all(u[k] for k in ("secret", "font", "none", "old")), "refused with a reason: a hidden value, a page's own setting, an unknown one, one that changed again", u)
        P.ok(rows["again"]["clock"] is True, "an Undo can be undone", rows["again"]["clock"])
        P.ok(rows["off"]["h"] == [] and json.loads(hist.read_text()) == [], "turned off: the list is emptied and nothing more is written", rows["off"]["h"])
        P.ok(json.loads(conf.read_text())["sky_level"] == 2, "the undone value is in the settings file")
    with B.room("histlock") as w:
        (w / "h/.config/nyxus/settings.json").write_text('{"schema_version": 5}')
        rows, log = main_shell(w, ID + plan([600, 'SettingsStore.setValue("clock_24h", true);'], [900, 'root.say("lock", {});']), NYXUS_SHELL_ROLE="lock")
        P.ok("lock" in rows and not (w / "h/.local/state/nyxus/settings-history.json").exists(), "the lock screen's own instance writes no history", log[-400:])


def part_history_all(P):
    part_history(P)                                 # one after the other: both write the throwaway tree's shell.qml
    part_two_shells(P)
    part_safe_copy(P)
    part_off_while_down(P)


# ── W2-28 ───────────────────────────────────────────────────────────────────
def part_bisect(P):
    C = load(QS / "condition-io.py", "t115_condition")
    T = datetime(2026, 12, 20, 12, 0)
    at = lambda h: (T + timedelta(hours=h)).isoformat(timespec="seconds")
    pk = lambda ver, base, *needs: {"ver": ver, "base": base, "needs": set(needs)}
    db = {"viewer": pk("2", "viewer", "libpic"), "libpic": pk("5", "libpic", "zmath"), "zmath": pk("9", "zmath"), "libpic-tools": pk("5", "libpic"), "other": pk("1", "other"),
          "linux": pk("7", "linux"), "far": pk("3", "far")}
    up = lambda n, a, b: {"name": n, "ver": "%s -> %s" % (a, b)}
    t = lambda h, *ups: {"when": at(h), "upgraded": list(ups), "installed": [], "removed": [], "downgraded": []}
    tx = [t(-2, up("libpic", 4, 5), up("libpic-tools", 4, 5), up("other", 0, 1)), t(-30, up("zmath", 8, 9), up("linux", 6, 7)), t(-100, up("viewer", 1, 2)), t(3, up("far", 2, 3))]
    C._owner = lambda path: "viewer" if path.endswith("viewer") else ""
    crash = {"kind": "crash", "name": "viewer", "path": "/usr/bin/viewer", "first": at(0)}
    s = C._rank(crash, tx, db)
    P.ok([x["name"] for x in s] == ["libpic", "zmath", "linux"], "the likeliest first: what it uses, what that needs, then the system; nothing without a reason, before the three days or after it", s)
    P.ok([x["name"] for x in C._rank(dict(crash, kind="kernel", path=""), tx, db)] == ["linux"], "a kernel fault points at the kernel")
    P.ok(C._rank(dict(crash, path="/home/x/own"), [t(-2, up("other", 0, 1))], db) == [], "an unknown program and an unrelated update: no suspect is made up")
    w = lambda name, txs=tx, base=db, last={}: C._way_back(next(x for x in s if x["name"] == name), txs, base, last)
    P.ok(w("libpic")["down"] == ["libpic=4", "libpic-tools=4"], "packages that were built together go back together", w("libpic"))
    P.ok("down" not in w("zmath") and "libpic" in w("zmath")["no"], "not offered when something newer may need the new version", w("zmath"))
    P.ok("down" not in w("linux") and "core" in w("linux")["no"], "a core part is never put back alone", w("linux"))
    P.ok("down" not in w("libpic", base=dict(db, libpic=pk("6", "libpic"))), "nor one that has changed again since")
    last = {"found": True, "undo": "ok", "pair": "10..11", "count": 3, "upgraded": [{"name": "libpic", "from": "4", "to": "5"}]}
    P.ok(w("libpic", last=last).get("undo") == "10..11" and "undo" not in w("zmath", last=last), "the whole update can be undone only when it is the newest one")
    P.ok("undo" not in w("libpic", last=dict(last, undo="oldtool")), "and only when the undo tool can be pinned to it")

    ev = lambda d, exe: {"kind": "crash", "exe": exe, "t": (T - timedelta(days=d)).isoformat(timespec="seconds")}
    p = C._problems({"events": [ev(0, "/a"), ev(1, "/a"), ev(12, "/a"), ev(3, "/b")], "failed_units": []})
    P.ok([(x["name"], x["count"], x["first"]) for x in p] == [("a", 2, ev(1, "")["t"]), ("b", 1, ev(3, "")["t"])], "after a quiet week it counts as a new problem", p)

    with tempfile.TemporaryDirectory(prefix="t115-db-") as d:
        for n, body in (("a-1", "%NAME%\na\n\n%VERSION%\n1\n\n%DEPENDS%\nlibz.so>=2\nb\nghost\n"), ("b-2", "%NAME%\nb\n\n%VERSION%\n2\n\n%BASE%\nbb\n\n%PROVIDES%\nlibz.so=2\n")):
            (pathlib.Path(d) / n).mkdir()
            (pathlib.Path(d) / n / "desc").write_text(body)
        P.ok(C._local_db(d) == {"a": pk("1", "a", "b"), "b": pk("2", "bb")}, "pacman's records: a library is found through the package that provides it", C._local_db(d))

    # the whole answer, with the earlier version there, unsigned, and gone
    now = datetime.now()
    tx2 = [{"when": (now - timedelta(hours=5)).isoformat(timespec="minutes"), "upgraded": [up("libpic", 4, 5)], "installed": [], "removed": [], "downgraded": []}]
    C.history = lambda days: {"ok": True, "transactions": tx2}
    C.reliability = lambda days: {"events": [{"kind": "crash", "exe": "/usr/bin/viewer", "t": (now - timedelta(hours=1)).isoformat(timespec="seconds")}], "failed_units": []}
    C._local_db = lambda: {k: v for k, v in db.items() if k != "libpic-tools"}
    for state, files in (("ready", ["/c/libpic-4"]), ("no-signature", None), ("not-cached", None)):
        C._tool = lambda name, *a, state=state: {"packages": [{"name": "libpic", "version": "4", "state": state, "file": "/c/libpic-4"}]} if name == "snapshots-io.py" else {}
        a = C.suspects()["problems"][0]["suspects"][0]
        P.ok(a.get("files") == files and (files or a["no"]), "an earlier version that is %s: %s" % (state, "offered" if files else "not offered"), a)


def part_window(P):
    sus = {"ok": True, "problems": [{"kind": "crash", "name": "viewer", "first": "2026-12-20T12:00:00", "last": "2026-12-20T12:00:00", "count": 2,
           "suspects": [{"name": "libpic", "from": "4", "to": "5", "when": "2026-12-20T10:00", "why": "viewer uses it", "down": ["libpic=4"], "files": ["/c/libpic-4.pkg.tar.zst"]}]}], "quiet": []}
    with B.room("win") as w:
        (w / "sus.json").write_text(json.dumps(sus))
        B.stub(w, "python3", 'case "$*" in *"condition-io.py suspects"*) cat "$W/sus.json";; *transaction*) echo \'{"event":"done","ok":true}\';; *) echo "{}";; esac')
        B.stub(w, "systemd-run", "exit 1")
        B.link(w, "flock", "date", "printenv", "setsid", "tail", "timeout", "sleep", "mv", "umask")
        rows, log = B.qml(w, "win", """Condition { id: win } Component.onCompleted: { Bus.conditionGo = "Changes"; Bus.conditionOpen = true; }
            """ + plan(["function () { return win.susLoaded; }", 'root.say("list", { tab: win.tab, n: win.susRows.length, title: win.susTitle(win.susRows[0].p) }); win.undoStart("downgrade", win.susRows[1].s.files, false, "x");'],
                       ["function () { return !win.undoJob.busy && win.undoJob.phase !== ''; }", 'root.say("down", { line: win.undoLine }); win.undoStart("rollback", ["--expect=10..11"], false, "x");'],
                       [1500, 'root.say("undo", {});']), W=w)
        if not B.got_all(P, rows, ["list", "down", "undo"], log, "the real Condition window"):
            return
        P.ok((rows["list"]["tab"], rows["list"]["n"], rows["list"]["title"]) == ("Changes", 2, "viewer stopped working 2 times"), "the Changes page lists the trouble and its suspect", rows["list"])
        c = [x for x in B.calls(w, "python3") if "transaction" in x]
        P.ok(len(c) == 2 and c[0].endswith("store-io.py transaction downgrade pacman /c/libpic-4.pkg.tar.zst"), "Put back: the Store's own downgrade, with exactly that file", c)
        P.ok(len(c) == 2 and "transaction rollback pacman --expect" in c[1] and "10..11" in c[1], "Undo: pinned to the update that was shown", c)
        P.ok("is back" in rows["down"]["line"], "and the page says how it came out", rows["down"])


def part_lint(P):
    lint = "/usr/lib/qt6/bin/qmllint"
    if not os.access(lint, os.X_OK):
        return P.skip("qmllint is not installed")
    for f in ("Clipboard", "FlyCard", "EmojiPicker", "SetPagePrinters", "SettingsStore", "Condition"):
        r = subprocess.run([lint, "-I", str(QS), str(QS / (f + ".qml"))], capture_output=True, text=True)
        P.ok(r.returncode == 0, "qmllint %s.qml" % f, (r.stdout + r.stderr)[-500:])


PARTS = [("W2-18", "clipboard and emoji", part_clip), ("W2-20", "printers and scanners", part_print), ("W2-25", "who changed that", part_history_all),
         ("W2-28", "what changed before it broke", part_bisect), ("W2-28w", "the Changes page", part_window), ("lint", "qmllint", part_lint)]


def main():
    work = pathlib.Path(tempfile.mkdtemp(prefix="t115-tree-"))
    try:
        B.TREE["qs"] = B.real("qs")
        if not B.TREE["qs"]:
            print("FAIL qs is not installed, so the real QML could not be run")
            return 1
        B.TREE["dir"] = work / "quickshell"
        shutil.copytree(QS, B.TREE["dir"], ignore=shutil.ignore_patterns("__pycache__", "*.bak*", ".git", "archive", "tests"))

        def one(job):
            P = B.Part(job[0], job[1])
            try:
                job[2](P)
            except Exception as e:  # noqa: BLE001 - a part that breaks is a failure of that part, the others still count
                P.ok(False, "the part ran to its end", traceback.format_exc()[-900:] or e)
            return P
        with concurrent.futures.ThreadPoolExecutor(3) as ex:
            parts = list(ex.map(one, PARTS))
    finally:
        shutil.rmtree(work, ignore_errors=True)
    for P in parts:
        print("\n%s: %s" % (P.name, P.title))
        print("\n".join(P.rows))
    bad, n = sum(P.bad for P in parts), sum(len(P.rows) for P in parts)
    print("\ntest_wave2_unlocked_craft: %s" % ("PASS (%d checks)" % n if not bad else "FAIL (%d of %d)" % (bad, n)))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
