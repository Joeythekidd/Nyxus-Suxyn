#!/usr/bin/env python3
"""T-0264: what the new look of Notes says is true. The real Notes window on real note files, in a throwaway home, offscreen.
  1. The days ahead, the notes' own lists and what is due next are read from the notes (NotesModel.js under node).
  2. No note open: the notes written last and what is due next stand on the page; a locked note tells nothing of itself.
  3. Tasks: beside the to-dos the next seven days and each note's list stand; a window too narrow keeps the list alone.
  4. No notes: nothing of it is there.
  5. T-0269: a notes folder that can not be read is not an empty notebook: it is said, no 0 stands for it, and Try again brings
     the notes back; notes that were read before stay on the page.
Run: python3 -B tests/test_t0264_notes_look.py [parts]     exit 0 = PASS, 77 = the repository's own tests are not beside this tree"""
import datetime, json, os, pathlib, shutil, subprocess, sys, tempfile, time, traceback

QS = pathlib.Path(__file__).resolve().parent.parent
if not (QS.parent / "tests/test_audit_pack_data_safety.py").is_file():
    print("the repository's tests are not beside this tree")
    sys.exit(77)
sys.path.insert(0, str(QS.parent / "tests"))
import test_audit_pack_data_safety as A  # noqa: E402  (its rooms and its QML runner)

day = lambda n: (datetime.date.today() + datetime.timedelta(days=n)).isoformat()
NOTES = {"Shed.md": "# Shed\n\nThe roof first.\n\n- [ ] Measure @%s\n- [ ] Boards @%s\n- [x] Sketch @%s\n- [ ] Paint\n" % (day(0), day(3), day(1)),
         "Walk.md": "# Walk\n\nAlong the harbour.\n\n- [ ] Thermos @%s\n- [ ] Old boots @%s\n- [ ] Ferry @%s\n" % (day(3), day(-2), day(12)),
         "Soup.md": "# Soup\n\nLeeks and cream.\n",
         "Key.md": "NYXUS-NOTE-LOCK-v1\n# Key\n\n- [ ] Hidden thing @%s\n" % day(2)}
WINDOW = r"""
    Notes { id: m; implicitWidth: WIDE; implicitHeight: 800; Component.onCompleted: Bus.notesOpen = true }
    function texts() { var out = []; (function walk(o, d) { if (!o || d > 70 || o.visible === false || o.opacity === 0) return; if (typeof o.text === "string" && o.text.length && o.font !== undefined) out.push(o.text);
        var k = o.data || o.children || []; for (var i = 0; i < k.length; i++) walk(k[i], d + 1);
        if (o.contentItem && o.contentItem !== o) walk(o.contentItem, d + 1); })(m, 0); return out; }
    function press(mark) { var hit = null; (function walk(o, d) { if (!o || hit || d > 70 || o.visible === false) return; if (o.mark === mark && typeof o.tapped === "function") { hit = o; return; }
        var k = o.data || o.children || []; for (var i = 0; i < k.length; i++) walk(k[i], d + 1);
        if (o.contentItem && o.contentItem !== o) walk(o.contentItem, d + 1); })(m, 0); if (hit) hit.tapped(); return !!hit; }
    function folder(how) { Quickshell.execDetached(["chmod", how, Quickshell.env("HOME") + "/.config/nyxus/notes"]); }
    function now() { return { w: m.width, h: m.height, texts: root.texts(), n: m.notes.length, open: m.selectedPath }; }
"""
SHOT = '[function () { return true; }, function () { root.say("%s", root.now()); try { %s } catch (e) { console.warn(e); } }, %d]'
saw = lambda s, t: any(t in x for x in s["texts"])


def window(P, name, notes, wide, steps, shut=False):
    with A.room("t264n") as w:
        d = w / "h/.config/nyxus/notes"
        d.mkdir(parents=True, exist_ok=True)
        for i, (f, body) in enumerate(notes.items()):
            (d / f).write_text(body)
            t = int(time.time()) - i             # the first one is the newest: not left to whether a second passes meanwhile
            os.utime(d / f, (t, t))
        A.link(w, "python3", "chmod", "mv")
        plan = ",\n        ".join(SHOT % (what, do, ms // 100) for ms, what, do in [(2500, "began", "")] + steps + [(300, "last", "Qt.quit();")])
        d.chmod(0 if shut else 0o700)
        try:
            r, log = A.qml(w, name, WINDOW.replace("WIDE", str(wide)) + "    property var plan: [\n        %s\n    ]\n" % plan)
        finally:
            d.chmod(0o700)
        new = [x for x in log.splitlines() if any(f in x for f in ("NotesPlan", "NotesDesk", "NotesTasks", "Notes.qml", "NotesModel")) and any(e in x for e in ("Error", "Unable to assign", "Binding loop"))]
        P.ok(not new, "%s: the new parts run without a complaint" % name, "\n".join(new[:6]))
        return r if A.got_all(P, r, [s[1] for s in steps], log, "%s, the real Notes window" % name) else None


def part_logic(P):
    js = (QS / "NotesModel.js").read_text().replace(".pragma library", "") + r"""
var now = new Date(2026, 11, 30, 23, 30);
function n(t, o) { return enrich(Object.assign({ title: t, name: t, body: "", mtime: 1 }, o)); }
var all = [n("a", { body: "- [ ] x @2026-12-30\n- [ ] y @2027-01-02\n- [x] z @2026-12-31\n- [ ] free\n" }), n("b", { mtime: 2, body: "- [ ] late @2026-12-01\n- [ ] far @2027-02-01\n- [ ] w @2027-01-02\n- [ ] v @2027-01-05\n" }),
           n("c", { body: "- [x] all done\n" }), n("l", { locked: true, body: "- [ ] secret @2026-12-31\n" })];
var dd = daysAhead(all, now, 7);
console.log(JSON.stringify({ days: dd.map(function (d) { return [d.iso, d.rows.map(function (r) { return r.task.text; }).join()]; }), lists: listsOf(all).map(function (x) { return x.title; }),
    due: dueNext(all).map(function (r) { return r.task.text; }), none: [daysAhead([], now, 7).length, listsOf([]).length, dueNext([]).length] }));"""
    r = subprocess.run(["node", "-"], input=js, capture_output=True, text=True, timeout=30)
    d = json.loads(r.stdout or "{}")
    P.ok(d.get("days") == [["2026-12-30", "x"], ["2026-12-31", ""], ["2027-01-01", ""], ["2027-01-02", "y,w"], ["2027-01-03", ""], ["2027-01-04", ""], ["2027-01-05", "v"]],
         "seven days over the turn of the year, each with what is open and due on it", (d, r.stderr[-300:]))
    P.ok(d.get("lists") == ["b", "a"], "the notes with something open, most to do first", d)
    P.ok(d.get("due") == ["late", "x", "w", "y", "v", "far"], "what is due next, the nearest first, nothing done and nothing locked", d)
    P.ok(d.get("none") == [7, 0, 0], "an empty notebook", d)


def part_wide(P):
    r = window(P, "wide", NOTES, 1280, [(300, "first", "m.selectedPath = '';"), (600, "desk", "m.scope = 'tasks';"), (900, "tasks", "")])
    if not r:
        return
    s, t = r["desk"], r["desk"]["texts"]
    P.ok(s["n"] == 4 and saw(s, "WRITTEN LAST") and saw(s, "DUE NEXT") and saw(s, "No note open"), "no note open: the notes written last and what is due next", t)
    P.ok(all(x in t for x in ("Measure", "Old boots", "Thermos")) and "Sketch" not in t and not saw(s, "Hidden thing"), "what is due, not what is done, and nothing out of a locked note", t)
    s, t = r["tasks"], r["tasks"]["texts"]
    P.ok(saw(s, "THE NEXT SEVEN DAYS") and saw(s, "NOTE BY NOTE") and saw(s, "1/4 done") and saw(s, "0/3 done"), "beside the to-dos: the days ahead and each note's list", t)
    days = t[t.index("THE NEXT SEVEN DAYS"):t.index("NOTE BY NOTE")]
    P.ok([x for x in days if x in ("Measure", "Boards", "Thermos", "Sketch", "Ferry", "Old boots", "Hidden thing")] == ["Measure", "Boards", "Thermos"], "a day shows what is due on it, nothing done, late, far or locked", days)


def part_narrow(P):
    r = window(P, "narrow", NOTES, 700, [(300, "first", "m.selectedPath = '';"), (600, "desk", "m.scope = 'tasks';"), (900, "tasks", "")])
    if r:
        s = r["tasks"]
        P.ok(s["w"] <= 720 and saw(s, "Measure") and not saw(s, "NOTE BY NOTE"), "a narrow window keeps the to-dos alone", (s["w"], s["texts"]))


def part_empty(P):
    r = window(P, "empty", {}, 1280, [(300, "first", "m.selectedPath = '';"), (600, "desk", "m.scope = 'tasks';"), (900, "tasks", "")])
    if r:
        P.ok(saw(r["desk"], "Nothing here yet.") and not saw(r["desk"], "WRITTEN LAST") and not saw(r["tasks"], "NOTE BY NOTE") and saw(r["tasks"], "All clear"), "an empty notebook starts as it did", r)


def part_unread(P):
    r = window(P, "unread", NOTES, 1280, [(600, "shut", "m.scope = 'tasks';"), (600, "tasks", "root.folder('700');"), (900, "open", "root.press('Try again');"), (2500, "back", "root.folder('000');"),
                                          (900, "gone", "m.refresh();"), (2500, "later", "root.folder('700');")], shut=True)
    if not r:
        return
    for k in ("shut", "tasks"):
        P.ok(r[k]["n"] == 0 and saw(r[k], "Your notes can't be read right now.") and saw(r[k], "Try again") and not saw(r[k], "Nothing here yet.") and not saw(r[k], "All clear")
             and not any(x in ("0", "0 notes") for x in r[k]["texts"]), "the notes folder can not be read (%s): that is said, and no 0 stands for it" % k, r[k]["texts"])
    P.ok(r["back"]["n"] == 4 and not saw(r["back"], "can't be read"), "Try again: the notes are there", (r["back"]["n"], r["back"]["texts"]))
    P.ok(r["later"]["n"] == 4 and saw(r["later"], "Your notes can't be read right now.") and saw(r["later"], "Measure"), "it can not be read later on: the notes stay on the page, and it is said", (r["later"]["n"], r["later"]["texts"]))


PARTS = {"logic": part_logic, "wide": part_wide, "narrow": part_narrow, "empty": part_empty, "unread": part_unread}


def main():
    work = pathlib.Path(tempfile.mkdtemp(prefix="t264n-"))
    bad = n = 0
    try:
        A.TREE["qs"] = A.real("qs")
        if not A.TREE["qs"]:
            print("FAIL qs is not installed, so the real window could not be run")
            return 1
        # a screen as wide as a real one: the offscreen one is 800 wide and would hold every window to that
        (work / "screen.json").write_text(json.dumps({"screens": [{"name": "s", "x": 0, "y": 0, "width": 1920, "height": 1200, "logicalDpi": 96, "logicalBaseDpi": 96, "dpr": 1}]}))
        (work / "qs").write_text('#!/bin/bash\nexport QT_QPA_PLATFORM="offscreen:configfile=%s"\nexec "%s" "$@"\n' % (work / "screen.json", A.TREE["qs"]))
        (work / "qs").chmod(0o755)
        A.TREE["qs"] = str(work / "qs")
        A.TREE["dir"] = work / "quickshell"
        shutil.copytree(QS, A.TREE["dir"], ignore=shutil.ignore_patterns("__pycache__", "*.bak*", ".git", "archive", "tests"))
        for name in sys.argv[1:] or list(PARTS):
            P = A.Part(name, PARTS[name].__name__)
            try:
                PARTS[name](P)
            except Exception:  # noqa: BLE001 - a part that breaks is a failure of that part
                P.ok(False, "the part ran to its end", traceback.format_exc()[-900:])
            print("\n%s\n%s" % (P.name, "\n".join(P.rows)))
            bad, n = bad + P.bad, n + len(P.rows)
    finally:
        shutil.rmtree(work, ignore_errors=True)
    print("\n%s: %s  %d of %d checks" % (pathlib.Path(sys.argv[0]).stem, "PASS" if not bad else "FAIL", n - bad, n))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
