#!/usr/bin/env python3
"""T-0151: the sticky notes, their places on the desktop and the screenshot settings are never written over unread.

The real Widgets.qml and ShotHub.qml in a private, headless compositor (cage) and throwaway homes, with the plan runner of
test_audit_pack_data_safety.py.
sticky.txt and sticky-desk.json closed when the shell starts, then readable again: what was written meanwhile and what is
in the files end up together. Normal use writes the same files as before.
Run: python3 -B tests/test_t0151_sticky.py [part ...]     (exit 0 = PASS)     T151_TREE=<checkout> tests another tree
"""
import concurrent.futures, json, os, pathlib, re, shutil, subprocess, sys, tempfile, traceback
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import test_audit_pack_data_safety as A  # noqa: E402

QS = pathlib.Path(os.environ.get("T151_TREE") or pathlib.Path(__file__).resolve().parent.parent) / "quickshell"
STATE = ".local/state/nyxus"
TEXT = "- [ ] Milk\n- [ ] Bread\n## Work\n- [ ] Call Ann\n"
DESK = {"notes": [{"name": "Work", "x": 10, "y": 20, "w": 280, "h": 300, "color": "teal", "top": False, "size": "m"}]}
HOST = r"""
    Loader { id: hl; active: SettingsStore.loaded; sourceComponent: Widgets { } }
    readonly property var host: hl.item
    readonly property string st: Quickshell.env("HOME") + "/.local/state/nyxus/"
    Process { id: sh }
    function run(cmd) { sh.running = false; sh.command = ["sh", "-c", "cd " + root.st + " && " + cmd]; sh.running = true; }
    function now() { return { text: host.rawText, desk: host.deskList.map(function (e) { return e.name; }), saved: host.noteSavedAt }; }
"""


def home(w, text=TEXT, desk=json.dumps(DESK)):
    s = w / "h" / STATE
    s.mkdir(parents=True)
    (w / "h/.config/nyxus/settings.json").write_text(json.dumps({"schema_version": 5}))
    if text is not None:
        (s / "sticky.txt").write_bytes(text if isinstance(text, bytes) else text.encode())
    if desk is not None:
        (s / "sticky-desk.json").write_text(desk)
    A.link(w, "python3", "chmod", "ln", "cp", "mv", "grep")
    return s


def qml(w, name, body, secs=45):
    """One run of the real tree with `body` as its entry, in a cage of its own. -> ({step: reading}, log)"""
    entry, rt = A.TREE["dir"] / ("zz_t151_%s.qml" % name), tempfile.mkdtemp(prefix="t151-", dir="/tmp")      # a socket's path must be short
    entry.write_text(A.HEAD + body + A.PLAN, encoding="utf-8")
    A.link(w, "sh", "sleep", "env", "true", "bash")
    for t in ("hyprctl", "udevadm", "nyxus-brightness", "notify-send"):
        A.stub(w, t)
    env = {"LANG": "C.UTF-8", "PATH": str(w / "bin"), "HOME": str(w / "h"), "XDG_RUNTIME_DIR": rt, "PYTHONDONTWRITEBYTECODE": "1", "T90_OUT": str(w),
           "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/a", "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent/b", "NYXUS_LOOK_SOCK": str(w / "no"), "NYXUS_LOOK_FILE": str(w / "no-look/look"),
           "WLR_BACKENDS": "headless", "WLR_LIBINPUT_NO_DEVICES": "1", "WLR_RENDERER": "pixman", "QT_QPA_PLATFORM": "wayland", "LIBGL_ALWAYS_SOFTWARE": "1", "NYXUS_FORECAST_NOFETCH": "1"}
    try:
        r = subprocess.run(["/usr/bin/timeout", "-k", "5", str(secs), A.real("cage"), "--", A.TREE["qs"], "-p", str(entry)], env=env, capture_output=True, text=True, errors="replace")
    finally:
        shutil.rmtree(rt, ignore_errors=True)
    log = re.sub(r"\x1b\[[0-9;]*m", "", r.stdout + r.stderr)
    return {d["step"]: d for d in map(json.loads, re.findall(r"T90 (\{.*\})", log))}, log


def beside(s):
    return sorted(p.name for p in s.iterdir() if p.name.startswith("sticky") and (".corrupt-" in p.name or ".kept-" in p.name))


def said(w):
    return (w / "calls").read_text(errors="replace")


def closed(P):
    body = HOST + r"""
    property var plan: [
        [function () { return !!root.host; }, function () { }, 5],
        [1200, function () { root.say("start", root.now()); root.host.addLine("Eggs"); root.host.noteNewOnDesk(5, 5); root.host.noteSaveNow(); }],
        [2500, function () { root.say("held", root.now()); root.run("chmod 600 sticky.txt sticky-desk.json"); }],
        [800, function () { root.host.addLine("Tea"); root.host.noteSaveNow(); var n = root.host.deskList[0]; if (n) root.host.deskSet(n.name, { x: 77 }); }],
        [3000, function () { root.say("open", root.now()); root.host.addLine("Salt"); root.host.noteSaveNow(); }],
        [1500, function () { root.say("end", root.now()); Qt.quit(); }]
    ]
"""
    with A.room("t151c") as w:
        s = home(w)
        t, d = s / "sticky.txt", s / "sticky-desk.json"
        t.chmod(0), d.chmod(0)
        rows, log = qml(w, "closed", body)
        t.chmod(0o600), d.chmod(0o600)
        if not A.got_all(P, rows, ["start", "held", "open", "end"], log, "both files closed at the start"):
            return
        now = t.read_text()
        P.ok(all(x in now for x in ("Milk", "Bread", "## Work", "Call Ann")), "sticky.txt: every line that was in it is still there", now)
        P.ok(all(x in now for x in ("Eggs", "Tea", "Salt")), "   and so is what was written while it was closed, and after", now)
        n = json.loads(d.read_text())["notes"]
        P.ok("Work" in [e["name"] for e in n] and n[[e["name"] for e in n].index("Work")]["color"] == "teal" and len(n) == 2, "sticky-desk.json: the note that was out stays out, beside the new one", n)
        P.ok("sticky.txt" in said(w) + log or "sticky.txt" in json.dumps(rows), "the person is told", said(w)[-400:])
        P.ok(rows["held"]["saved"] == "", "it does not say Saved while nothing was saved", rows["held"])


def normal(P):
    body = HOST + r"""
    property var plan: [
        [function () { return !!root.host && root.host.rawText !== ""; }, function () { }, 3],
        [600, function () { root.say("start", root.now()); }],
        [600, function () { root.host.addLine("Eggs"); root.host.noteSaveNow(); root.host.noteToggle(0); }],
        [function () { return root.host.noteSavedAt !== ""; }, function () { }, 9],
        [1800, function () { root.say("saved", root.now()); root.run("printf '%s' '- [ ] From an editor' > sticky.txt"); }],
        [function () { return root.host.rawText.indexOf("editor") > 0; }, function () { root.say("outside", root.now()); root.host.addLine("Again"); root.host.noteSaveNow();
            root.run("n=0; until grep -q Again sticky.txt; do n=$((n+1)); [ $n -lt 3000 ] || exit; done; printf '%s' '- [ ] Right behind it' > new; mv new sticky.txt"); }, 9],
        [function () { return root.host.rawText.indexOf("behind") > 0; }, function () { root.say("behind", root.now()); root.host.notePutBackAll(); }, 9],
        [1500, function () { root.say("end", root.now()); Qt.quit(); }]
    ]
"""
    with A.room("t151n") as w:
        s = home(w)
        rows, log = qml(w, "normal", body)
        if not A.got_all(P, rows, ["start", "saved", "outside", "behind", "end"], log, "normal use"):
            return
        P.ok(rows["start"]["text"] == TEXT and rows["start"]["desk"] == ["Work"], "the notes are read as before", rows["start"])
        P.ok("Eggs" in rows["saved"]["text"] and "- [x] Milk" in rows["saved"]["text"] and rows["saved"]["saved"] != "", "a line and a tick right after it are both kept, and it says Saved", rows["saved"])
        P.ok(rows["outside"]["text"].strip() == "- [ ] From an editor", "a change made in an editor still arrives", rows["outside"])
        P.ok(rows["behind"]["text"].strip() == "- [ ] Right behind it", "   also one made right behind a save, before its helper has ended", (rows["behind"], (s / "sticky.txt").read_text()))
        P.ok(json.loads((s / "sticky-desk.json").read_text()) == {"notes": []} and beside(s) == [], "Put all back empties the list, nothing is set aside", beside(s))
        bad = [x for x in log.split("\n") if "Widgets.qml" in x and any(e in x for e in ("TypeError", "ReferenceError", "Binding loop", "Unable to assign"))]
        P.ok(not bad, "no error in the log", bad)


def first(P):
    body = HOST + r"""
    property var plan: [
        [function () { return !!root.host; }, function () { }, 5],
        [1200, function () { root.host.addLine("Eggs"); root.host.noteNewOnDesk(5, 5); }],
        [2800, function () { root.say("end", root.now()); Qt.quit(); }]
    ]
"""
    with A.room("t151f") as w:
        s = home(w, None, None)
        rows, log = qml(w, "first", body)
        if not A.got_all(P, rows, ["end"], log, "a first start"):
            return
        P.ok("Eggs" in (s / "sticky.txt").read_text() and len(json.loads((s / "sticky-desk.json").read_text())["notes"]) == 1, "both files are made", sorted(p.name for p in s.iterdir()))
        P.ok("notify-send" not in said(w) and beside(s) == [], "and nothing is said", said(w))


def damaged(P):
    body = HOST + r"""
    property var plan: [
        [function () { return !!root.host; }, function () { }, 5],
        [2500, function () { root.say("start", root.now()); root.host.addLine("Eggs"); root.host.noteNewOnDesk(5, 5); }],
        [3000, function () { root.say("end", root.now()); Qt.quit(); }]
    ]
"""
    cut, odd = json.dumps(DESK)[:-9], json.dumps({"notes": DESK["notes"] + [5, {"x": 1}]})
    for what, raw, bak in (("cut, with a backup", cut, json.dumps(DESK)), ("cut, without one", cut, None), ("of the wrong shape", '{"notes": 5}', None), ("with entries that are no notes", odd, None)):
        with A.room("t151d") as w:
            s = home(w, b"- [ ] Caf\xe9\n- [ ] Bread\n", raw)
            if bak:
                (s / "sticky-desk.json.bak").write_text(bak)
            rows, log = qml(w, "damaged", body)
            if not A.got_all(P, rows, ["start", "end"], log, "sticky-desk.json " + what):
                continue
            n = json.loads((s / "sticky-desk.json").read_text())["notes"]
            P.ok(raw.encode() in [(s / x).read_bytes() for x in beside(s)], "sticky-desk.json %s: it is kept" % what, beside(s))
            P.ok(("Work" in [e["name"] for e in n]) == (bak is not None or raw == odd) and len(n) in (1, 2), "   the good notes are out, with the new one", n)
            P.ok(b"- [ ] Caf\xe9\n- [ ] Bread\n" in [(s / x).read_bytes() for x in beside(s)] and "Bread" in (s / "sticky.txt").read_text() and "Eggs" in (s / "sticky.txt").read_text(),
                 "   sticky.txt with a byte that is no UTF-8: kept, and the rest goes on", beside(s))


def pipe(P):
    body = HOST + r"""
    property var plan: [
        [function () { return !!root.host; }, function () { }, 5],
        [1500, function () { root.host.addLine("Eggs"); root.host.noteNewOnDesk(5, 5); }],
        [3000, function () { root.say("end", root.now()); Qt.quit(); }]
    ]
"""
    with A.room("t151p") as w:
        s = home(w, None, None)
        os.mkfifo(s / "sticky.txt")
        (s / "sticky-desk.json").symlink_to(w / "h/drive/x")
        rows, log = qml(w, "pipe", body, secs=40)
        if not A.got_all(P, rows, ["end"], log, "a pipe and a link to nothing"):
            return
        P.ok((s / "sticky.txt").is_fifo() and (s / "sticky-desk.json").is_symlink() and not (w / "h/drive").exists(), "both are left as they are", sorted(p.name for p in s.iterdir()))


def shots(P):
    body = r"""
    ShotHub { id: hub }
    Process { id: sh }
    property var plan: [
        [1200, function () { hub.setPref("delay", 3); }],
        [1500, function () { sh.command = ["chmod", "600", Quickshell.env("HOME") + "/.config/nyxus/screenshot.json"]; sh.running = true; }],
        [800, function () { hub.setPref("sound", true); hub.setPref("cursor", true); }],
        [1500, function () { root.say("end", { folder: hub.pref("folder"), sound: hub.pref("sound") }); Qt.quit(); }]
    ]
"""
    with A.room("t151s") as w:
        home(w, None, None)
        f = w / "h/.config/nyxus/screenshot.json"
        f.write_text(json.dumps({"folder": "/shots", "format": "jpg"}))
        f.chmod(0)
        rows, log = qml(w, "shots", body)
        f.chmod(0o600)
        if not A.got_all(P, rows, ["end"], log, "the screenshot settings"):
            return
        d = json.loads(f.read_text())
        P.ok(d == {"folder": "/shots", "format": "jpg", "sound": True, "cursor": True}, "closed: not written over; readable again: two changes at once are both in, the rest stays", d)
        P.ok("screenshot.json" in said(w), "the person is told", said(w)[-300:])


PARTS = {f.__name__: f for f in (closed, normal, first, damaged, pipe, shots)}


def main():
    A.TREE["qs"] = A.real("qs")
    if not A.TREE["qs"] or not A.real("cage") or os.getuid() == 0:
        print("FAIL qs or cage is not installed, or this is root, so it could not be tried")
        return 1
    want, work, bad = sys.argv[1:] or list(PARTS), pathlib.Path(tempfile.mkdtemp(prefix="t151-tree-")), 0
    try:
        A.TREE["dir"] = work / "quickshell"
        shutil.copytree(QS, A.TREE["dir"], ignore=shutil.ignore_patterns("__pycache__", "*.bak*", ".git", "archive", "tests"))

        def one(name):
            P = A.Part("PRP-0378", name)
            try:
                PARTS[name](P)
            except Exception:  # noqa: BLE001 - a part that breaks is a failure, the others still count
                P.ok(False, "the part ran to its end", traceback.format_exc()[-900:])
            return P
        with concurrent.futures.ThreadPoolExecutor(2) as ex:                # two shells at once at most
            for P in ex.map(one, want):
                print("\n%s\n%s" % (P.title, "\n".join(P.rows)), flush=True)
                bad += P.bad
    finally:
        shutil.rmtree(work, ignore_errors=True)
    print("\ntest_t0151_sticky: %s" % ("PASS" if not bad else "FAIL (%d)" % bad))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
