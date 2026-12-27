#!/usr/bin/env python3
"""T-0148: the running shell and a file it can not read.

  Reminders  (PRP-0372) a reminders.json that can not be read is not replaced by the one new reminder, the person is told, and
             both are there once it can be read. Damaged: the restored backup is not written over by what was added meanwhile.
  Store      (VER-0341) bad UTF-8, wrong shapes, a FIFO, closed at the start, damaged while in use, changed while closed.
  Clock      (PRP-0371) says which file it is, keeps it, and saves the change on top of it once it can be read.
  Calendar   (PRP-0373) heads that notice "could not be read", and "damaged" only when it was.

The real Reminders, ClockApp and CalendarApp, off-screen, in throwaway homes with a stand-in notify-send and no bus.
Run: python3 -B tests/test_t0148_windows.py     (exit 0 = PASS)     T148_TREE=<checkout> tests another tree
     ... test_t0148_windows.py clock     runs that part only
"""
import concurrent.futures, json, os, pathlib, shutil, sys, tempfile, time, traceback
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
import test_audit_pack_data_safety as A  # noqa: E402  (the rooms, the real shell off-screen and the plan runner)

A.QS = pathlib.Path(os.environ.get("T148_TREE") or A.REPO) / "quickshell"
FAR = 4070908800000
ONE = json.dumps([{"id": "a", "text": "Pills", "ts": FAR, "kind": "reminder", "since": 1}])
HELP = r"""
    property var told: []
    Connections { target: Sys; function onNotified(summary, body) { root.told.push(summary + "|" + body); } }
    function chmod(mode, path) { Quickshell.execDetached(["chmod", mode, Quickshell.env("HOME") + "/" + path]); }
    function sheet(top) { var hit = null; (function walk(o, d) { if (!o || hit || d > 60) return;
        if (typeof o.pick === "function" && o.codeMarks !== undefined && o.choices !== undefined) { hit = o; return; }
        var k = o.data || o.children || []; for (var i = 0; i < k.length; i++) walk(k[i], d + 1);
        if (o.contentItem && o.contentItem !== o) walk(o.contentItem, d + 1); })(top, 0); return hit; }
    function asked(top) { var s = root.sheet(top); return { shown: !!s && s.shown, title: s ? s.title : "", body: s ? s.body : "" }; }
"""


def texts(f):
    try:
        return sorted(i["text"] for i in json.loads(f.read_text()))
    except (OSError, ValueError) as e:
        return [str(e)]


def reminders(P):
    path = ".local/state/nyxus/reminders.json"
    names = "function names() { return Reminders.items.map(function (i) { return i.text; }).sort(); }\n    function add(t) { Reminders.add(%d, t, \"reminder\", \"none\", {}); }\n" % FAR
    body = HELP + names + r"""
    property var early: Reminders.items         // the store is there from the start, as in the shell
    property var plan: [
        [1800, function () { root.add("New one"); }],
        [1500, function () { root.say("closed", { names: root.names(), told: root.told }); root.chmod("600", "%s"); }],
        [1200, function () { root.add("Later"); }],
        [2500, function () { root.say("open", { names: root.names() }); root.chmod("0", "%s"); }],
        [800, function () { Reminders.remove(Reminders.items.filter(function (i) { return i.text === "Later"; })[0].id); }],
        [1200, function () { root.chmod("600", "%s"); }],
        [2500, function () { root.say("again", { names: root.names() }); Qt.quit(); }]
    ]
""" % (path, path, path)
    with A.room("t148r") as w:
        f = w / "h" / path
        f.parent.mkdir(parents=True)
        f.write_text(ONE)
        f.chmod(0)
        A.link(w, "python3", "cp", "chmod")
        rows, log = A.qml(w, "rem", body)
        f.chmod(0o600)
        if A.got_all(P, rows, ["closed", "open", "again"], log, "Reminders, not readable"):
            told = [t.split("|")[0] for t in rows["closed"]["told"] if "reminders.json can not be read" in t]
            P.ok(told == ["Reminders could not be loaded", "Reminders could not be saved"] and rows["closed"]["names"] == ["New one"],
                 "the person is told which file it is: at the start, and that the change is not saved", rows["closed"])
            P.ok(rows["open"]["names"] == ["Later", "New one", "Pills"], "once it can be read: the old one and both new ones", rows["open"])
            P.ok(rows["again"]["names"] == ["New one", "Pills"] and texts(f) == ["New one", "Pills"], "closed later on: the last change is saved when it opens", (rows["again"], texts(f)))
    for kind, before, want in (("closed for good", ONE, ["Pills"]), ("normal", ONE, ["New one", "Pills"]), ("no file yet", None, ["New one"])):
        with A.room("t148n") as w:
            f = w / "h" / path
            f.parent.mkdir(parents=True)
            if before:
                f.write_text(before)
            if kind == "closed for good":
                f.chmod(0)
            A.link(w, "python3", "cp")
            rows, log = A.qml(w, "rem2", HELP + names + '    property var plan: [[1800, function () { root.add("New one"); }], [2000, function () { root.say("end", { told: root.told }); Qt.quit(); }]]\n')
            if f.exists():
                f.chmod(0o600)
            P.ok("end" in rows and texts(f) == want, "%s: %s" % (kind, want), (rows, texts(f), log[-500:]))
            P.ok("end" in rows and bool(rows["end"]["told"]) == (kind == "closed for good"), "   and a message only when something went wrong", rows)
    with A.room("t148d") as w:                                            # damaged, a backup, and a reminder added at that moment
        f = w / "h" / path
        f.parent.mkdir(parents=True)
        f.write_text("{half")
        f.with_name("reminders.json.bak").write_text(ONE)
        A.link(w, "python3", "cp")
        rows, log = A.qml(w, "rem3", HELP + names + '    Timer { interval: 2; running: true; repeat: true; onTriggered: if (Reminders._base === null || Reminders._recovering === true) { running = false; root.say("while", {}); root.add("New one"); } }\n'
                          '    property var plan: [[4500, function () { root.say("end", { names: root.names(), told: root.told }); Qt.quit(); }]]\n')
        kept = [p.read_text() for p in f.parent.glob("reminders.json.corrupt-*")]
        P.ok("while" in rows and "end" in rows and texts(f) == ["New one", "Pills"] and kept == ["{half"], "damaged: set aside, and the restored list keeps its reminders beside the new one",
             (rows, texts(f), kept, log[-500:]))


def soon(ms):
    now = int(time.time() * 1000)
    return json.dumps([{"id": "al", "text": "Wake", "ts": now + ms, "kind": "alarm", "recur": "daily", "since": now - 1000, "created": now - 1000}, json.loads(ONE)[0]])


class Store:
    """Reminders and its file: the ways the file can be wrong, through the running shell (VER-0341, points 1 to 4, 6, 7 and 9)."""
    path = ".local/state/nyxus/reminders.json"
    more = HELP + r"""
    property var rang: []
    Connections { target: Reminders; function onFired(it) { root.rang.push(it.text); } }
    function add(t, ms, kind, recur) { Reminders.add(ms ? Date.now() + ms : %d, t, kind || "reminder", recur || "none", {}); }
    function sh(c) { Quickshell.execDetached(["sh", "-c", "cd \"$HOME/.local/state/nyxus\"; " + c]); }
    function st(s) { root.say(s, { names: Reminders.items.map(function (i) { return String(i.text); }).sort(), told: root.told, rang: root.rang }); }
""" % FAR

    def __init__(self, P):
        self.P = P

    def run(self, name, before, plan, prep=None, bak=None, clock=None):
        """-> (the readings, {file name: bytes}, the end of the log)"""
        with A.room("t148s") as w:
            f = w / "h" / self.path
            f.parent.mkdir(parents=True)
            if before is not None:
                f.write_bytes(before if isinstance(before, bytes) else before.encode())
            if bak:
                f.with_name(f.name + ".bak").write_text(bak)
            if clock:
                (w / "h/.config/nyxus/clock.json").write_text(clock)
            if prep:
                prep(f)
            A.link(w, "python3", "chmod", "printf", "gdbus")
            rows, log = A.qml(w, "st_" + self.P.title, self.more + "    property var plan: [" + ", ".join("[%s, function () { %s }]" % (t, c) for t, c in plan) + ", [50, function () { Qt.quit(); }]]\n")
            files = {}
            for p in [*f.parent.iterdir(), *(w / "h/.config/nyxus").iterdir()]:
                if p.is_file():
                    p.chmod(0o600)
                    files[p.name] = p.read_bytes()
            self.P.ok("end" in rows, "%s: it ran to its end" % name, log[-900:])
            return rows.get("end", {"names": [], "told": [], "rang": []}), files, rows

    @staticmethod
    def names(files):
        try:
            return sorted(i["text"] for i in json.loads(files["reminders.json"]))
        except (KeyError, ValueError, TypeError) as e:
            return [repr(e)]

    @staticmethod
    def aside(files, kind):
        return [v for k, v in files.items() if k.startswith("reminders.json.%s-" % kind)]


ADD, END = (1800, 'root.add("New one");'), (2500, 'root.st("end");')


def wrong(P):
    """The file is wrong when the shell starts."""
    S = Store(P)
    run, names, aside = S.run, S.names, S.aside
    # 1: one byte that is no UTF-8
    raw = json.dumps([{"id": "a", "text": "Ren@", "ts": FAR}]).encode().replace(b"@", b"\xe9")
    e, files, _ = run("bad UTF-8", raw, [ADD, END])
    P.ok(aside(files, "corrupt") == [raw] and names(files) == ["New one"] and len(e["told"]) == 1 and "damaged" in e["told"][0], "   the original is set aside, and it is said once", (e, files))
    # 2: entries of the wrong shape, 200 brackets
    raw = json.dumps([{"note": "mine"}, {"id": "a", "title": "Pills at 8", "ts": "2026-12-24T08:00"}, dict(json.loads(ONE)[0], color="red", days="x")]).encode()
    e, files, _ = run("wrong shape", raw, [ADD, (1200, 'root.add("Second");'), END])
    P.ok(aside(files, "kept") == [raw] and names(files) == e["names"] == ["New one", "Pills", "Second"], "   a copy of the whole file is kept, the good one goes on", (e, files))
    P.ok(len(e["told"]) == 1 and e["told"][0].startswith("Some reminders could not be used|") and b'"red"' in files["reminders.json"], "   said once, and a field from a newer version stays", (e, files))
    raw = b"[" * 200 + b"]" * 200
    e, files, _ = run("200 brackets", raw, [ADD, END])
    P.ok(aside(files, "corrupt") == [raw] and e["names"] == ["New one"] and len(e["told"]) == 1, "   set aside, and said", (e, files))

    # 3: no ordinary file
    def fifo(f):
        f.unlink()
        os.mkfifo(f)
    e, files, _ = run("a FIFO", ONE, [ADD, (1500, 'root.add("Tea", 1500, "alarm", "daily");'), (3500, 'root.st("end");')], prep=fifo)
    P.ok([t.split("|")[0] for t in e["told"] if "can not be read" in t] == ["Reminders could not be loaded", "Reminders could not be saved"], "   said at the start and with the first change, once each", e)
    P.ok(e["rang"] == ["Tea"] and e["names"] == ["New one", "Tea"], "   what is added is there and rings", e)
    # 4: closed at the start
    e, files, rows = run("closed at the start", soon(6000), [(2000, 'root.st("closed"); root.sh("chmod 600 reminders.json");'), (7000, 'root.st("end");')], prep=lambda f: f.chmod(0))
    P.ok([t.split("|")[0] for t in rows.get("closed", e)["told"]] == ["Reminders could not be loaded"], "   said at once, once, with nothing changed", rows)
    P.ok(e["names"] == ["Pills", "Wake"] and e["rang"] == ["Wake"], "   opened again: the list is back and rings", e)


def later(P):
    """It goes wrong while a good list is in use; the old alarms; and the everyday."""
    S = Store(P)
    run, names, aside = S.run, S.names, S.aside
    # 6: damaged while a good list is in use
    e, files, rows = run("damaged after an alarm rang", soon(4000), [(6000, 'root.add("Last");'), (1500, 'root.st("rang"); root.sh("printf {half > reminders.json");'), (3500, 'root.st("end");')])
    P.ok(rows.get("rang", e)["rang"] == ["Wake"] == e["rang"], "   it does not ring again", rows)
    P.ok(e["names"] == names(files) == ["Last", "Pills", "Wake"] and aside(files, "corrupt") == [b"{half"], "   the list in use is saved again, the last one too", (e, files))
    P.ok(len([t for t in e["told"] if "damaged" in t]) == 1, "   and it is said once", e)
    # 7: changed while it was closed, then damaged
    e, files, _ = run("changed while closed, then damaged", ONE, [(1500, 'root.sh("chmod 0 reminders.json");'), (700, 'Reminders.update("a", { text: "Pills EDITED" }); root.add("While closed");'),
                      (1500, 'root.sh("chmod 600 reminders.json; printf {half > reminders.json");'), (3500, 'root.st("end");')], bak=ONE)
    P.ok(e["names"] == names(files) == ["Pills EDITED", "While closed"], "   the change survives", (e, files))
    e, files, _ = run("closed, changed here, replaced by another program", ONE, [(1500, 'root.sh("chmod 0 reminders.json");'), (700, 'Reminders.update("a", { text: "Mine" });'),
                      (1200, "root.sh(\"printf '[{\\\"id\\\":\\\"z\\\",\\\"text\\\":\\\"Theirs\\\",\\\"ts\\\":4070908800000}]' > n; mv n reminders.json\");"), (3000, 'root.st("end");')])
    P.ok(e["names"] == names(files) == ["Mine", "Theirs"], "   both are there", (e, files))
    # 9: old alarms nobody can use
    clock_file = json.dumps({"zones": ["UTC"], "alarms": [{"h": 7, "m": 30, "days": 5}, {"h": 8, "m": 0, "label": "Good"}]})
    e, files, _ = run("odd old alarms", None, [(4000, 'root.st("end");')], clock=clock_file)
    P.ok(names(files) == e["names"] == ["Good"] and clock_file.encode() in [v for k, v in files.items() if k.startswith("clock.json.kept-")], "   the good one is moved, the original kept", (e, files))
    P.ok([t.split("|")[0] for t in e["told"]] == ["Some old alarms could not be used"], "   and it is said", e)
    # as always
    e, files, _ = run("60 in a burst", None, [(1, 'for (var i = 0; i < 40; i++) root.add("n" + i);'), (1500, 'for (var i = 40; i < 60; i++) root.add("n" + i);'), END])
    P.ok(len(names(files)) == len(e["names"]) == 60 and not e["told"], "   all there, without a word", (len(e["names"]), names(files), e["told"]))
    e, files, _ = run("first run", None, [(2500, 'root.st("end");')])
    P.ok(not e["told"] and "reminders.json" not in files, "   without a word, and no file yet", (e, files))


CLOCK = {"zones": ["Asia/Tokyo"], "labels": {"Asia/Tokyo": "Aiko"}, "page": "world", "alarms": [], "alarms_legacy": [{"h": 7, "m": 30}], "migrated_apps23": "2026-11-21",
         "focusLog": {"2026-12-20": 50}, "focusSessions": {"2026-12-20": [{"t": 1, "min": 50, "ok": True}]}}


def clock(P):
    body = HELP + r"""
    ClockApp { id: ck; Component.onCompleted: Bus.clockAppOpen = true }
    property var plan: [
        [function () { return root.asked(ck).shown; }, function () { root.say("open", { ask: root.asked(ck), sub: ck.subtitleText }); root.sheet(ck).pick(""); ck.addZone("America/Chicago"); }, 3],
        [1800, function () { root.say("refused", { ask: root.asked(ck), zones: ck.zones, unsaved: ck.unsaved }); root.chmod("600", ".config/nyxus/clock.json"); }],
        [600, function () { ck.addZone("Europe/Oslo"); }],
        [function () { return ck.fileHeld === true; }, function () { root.say("saved", { zones: ck.zones, sub: ck.subtitleText, date: ck.localDateText, unsaved: ck.unsaved }); ck.removeZone("Asia/Tokyo"); }, 3],
        [1800, function () { root.say("end", { zones: ck.zones, ask: root.asked(ck) }); Qt.quit(); }]
    ]
"""
    with A.room("t148c") as w:
        f = w / "h/.config/nyxus/clock.json"
        f.write_text(json.dumps(CLOCK))
        f.chmod(0)
        A.link(w, "python3", "chmod")
        rows, log = A.qml(w, "clock", body)
        f.chmod(0o600)
        now = json.loads(f.read_text())
        same = {k: now.get(k) for k in CLOCK if k not in ("zones", "labels")} == {k: v for k, v in CLOCK.items() if k not in ("zones", "labels")}
        if A.got_all(P, rows, ["open", "refused", "saved", "end"], log, "Clock, not readable"):
            o = rows["open"]
            P.ok(o["ask"]["title"] == "A saved file could not be read" and "clock.json can not be read" in o["ask"]["body"], "opened: the window says which file it is", o)
            P.ok(o["sub"] == "Your changes are not being saved", "and under its name that nothing is saved", o)
            P.ok(rows["refused"]["unsaved"] and "America/Chicago" in rows["refused"]["zones"] and not rows["refused"]["ask"]["shown"], "a change stays on screen, without a second question", rows["refused"])
            P.ok(rows["saved"]["zones"] == ["Asia/Tokyo", "America/Chicago", "Europe/Oslo"] and rows["saved"]["sub"] == rows["saved"]["date"] and not rows["saved"]["unsaved"],
                 "once it can be read: the cities from the file and both new ones, and no more warning", rows["saved"])
            P.ok(now["zones"] == ["America/Chicago", "Europe/Oslo"] and not rows["end"]["ask"]["shown"], "then it saves as always, removing too", now)
            P.ok(same, "the alarms, the migration stamp and the focus log are as they were", now)
    with A.room("t148e") as w:
        f = w / "h/.config/nyxus/clock.json"
        f.write_text("{half")
        f.with_name("clock.json.bak").write_text(json.dumps(CLOCK))
        A.link(w, "python3")
        rows, log = A.qml(w, "clock2", HELP + r"""
    ClockApp { id: ck; Component.onCompleted: Bus.clockAppOpen = true }
    property var plan: [[function () { return root.asked(ck).shown; }, function () { root.say("open", { ask: root.asked(ck), zones: ck.zones, sub: ck.subtitleText === ck.localDateText }); root.sheet(ck).pick("ok"); }, 3],
        [1200, function () { ck.load(); }], [1500, function () { root.say("seen", { ask: root.asked(ck) }); Qt.quit(); }]]
""")
        if A.got_all(P, rows, ["open", "seen"], log, "Clock, damaged"):
            o = rows["open"]
            P.ok(o["ask"]["title"] == "A saved file was damaged" and "clock.json.corrupt-" in o["ask"]["body"] and o["zones"] == ["Asia/Tokyo"] and o["sub"], "named, and the backup is on screen", o)
            P.ok(not rows["seen"]["ask"]["shown"], "Got it: not shown again", rows["seen"])


def calendar(P):
    for name, agenda, want in (("closed", "closed", "A saved file could not be read"), ("damaged", "{half", "A saved file was damaged"),
                               ("both", "both", "Some saved files were damaged or could not be read")):
        with A.room("t148k") as w:
            f, cals = w / "h/.config/nyxus/agenda.json", w / "h/.config/nyxus/calendars.json"
            f.write_text('{"items": []}' if agenda != "{half" else agenda)
            if agenda == "both":
                cals.write_text("{half")
            if agenda != "{half":
                f.chmod(0)
            A.link(w, "python3")
            rows, log = A.qml(w, "cal", HELP + r"""
    CalendarApp { id: cal; Component.onCompleted: Bus.calendarOpen = true }
    property var plan: [[function () { return root.asked(cal).shown; }, function () { root.say("open", root.asked(cal)); Qt.quit(); }, 3]]
""")
            P.ok(rows.get("open", {}).get("title") == want and "agenda.json" in rows["open"]["body"], "Calendar, %s: \"%s\"" % (name, want), (rows, log[-600:]))


def main():
    work, bad = pathlib.Path(tempfile.mkdtemp(prefix="t148-tree-")), 0
    try:
        A.TREE["qs"] = A.real("qs")
        if not A.TREE["qs"]:
            print("FAIL qs is not installed, so the real QML could not be run")
            return 1
        A.TREE["dir"] = work / "quickshell"
        shutil.copytree(A.QS, A.TREE["dir"], ignore=shutil.ignore_patterns("__pycache__", "*.bak*", ".git", "archive", "tests"))

        def one(job):
            P = A.Part("T-0148", job.__name__)
            try:
                job(P)
            except Exception:  # noqa: BLE001 - a part that breaks is a failure, the others still count
                P.ok(False, "the part ran to its end", traceback.format_exc()[-900:])
            return P
        with concurrent.futures.ThreadPoolExecutor(2) as ex:                # two shells at once at most
            parts = list(ex.map(one, [p for p in (wrong, later, reminders, clock, calendar) if p.__name__ in sys.argv[1:] or not sys.argv[1:]]))
        for P in parts:
            print("\n%s: %s\n%s" % (P.name, P.title, "\n".join(P.rows)))
            bad += P.bad
    finally:
        shutil.rmtree(work, ignore_errors=True)
    print("\ntest_t0148_windows: %s" % ("PASS" if not bad else "FAIL (%d)" % bad))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
