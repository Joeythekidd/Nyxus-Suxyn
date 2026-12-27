#!/usr/bin/env python3
"""T-0140, off screen, with the shell's own QML in throwaway homes (no display, no bus, no live compositor):

  words    the real System Monitor window, the real restore browser, and the shared button and field are given names that
           look like HTML. Every character is drawn as it is. Then once more with the fix taken out, to show that this
           test would see the fault. Reader's search marks its hits.
  gone     a screen goes away: the real WinCtl runs the planner again, once, also when it happens during a pass

Run: python3 -I -B tests/test_t0140_live.py     [words|control|gone]     (exit 0 = PASS; under a minute)
"""
import importlib.util, pathlib, re, shutil, sys, tempfile, traceback

HERE = pathlib.Path(__file__).resolve().parent
QS = HERE.parent / "quickshell"


def load(name):
    spec = importlib.util.spec_from_file_location(name, HERE / (name + ".py"))
    m = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(m)
    return m


S = load("test_snap_alttab_v2")         # its stand-in for Hyprland's sockets
B = S.B                                 # the bench: a sealed PATH, a home, one run of the real tree

WORDS = r"""
    function bad(w) { return "<b>" + w + "</b><img src='file:///none/" + w + ".png'>"; }
    Text { id: plain; visible: false; textFormat: Text.PlainText }
    Sysmon { id: mon }
    Reader { id: book }
    FloatingWindow { visible: true; implicitWidth: 1200; implicitHeight: 900; RecoveryBrowser { id: rec; width: 1200 }
        Column { id: kits; SetButton { text: root.bad("BUTTON") } SetField { width: 900; placeholder: root.bad("HINT") } }
        KitTip { id: tip; width: 40; height: 40; text: root.bad("KITTIP"); hovered: true } }
    // every Text that holds one of our words: how wide it is, and how wide the same characters are when drawn as they are
    function read(step, top) {
        var out = {}, seen = [];
        (function walk(o, d) {
            if (!o || d > 80 || seen.indexOf(o) >= 0) return;
            seen.push(o);
            var m = o.textFormat !== undefined && o.implicitWidth !== undefined ? /<b>([A-Z]+)</.exec(String(o.text)) : null;
            if (m) { plain.font = o.font; plain.text = o.text;
                (out[m[1]] = out[m[1]] || []).push(Math.round(o.implicitWidth) >= Math.round(plain.implicitWidth) - 2); }
            var k = []; [o.data, o.children].forEach(function (l) { for (var i = 0; l && i < l.length; i++) k.push(l[i]); });
            if (o.contentItem && o.contentItem !== o) k.push(o.contentItem);
            if (o.item) k.push(o.item);
            k.forEach(function (c) { walk(c, d + 1); });
        })(top, 0);
        root.say(step, { got: out });
    }
    property var plan: [
        [500, function () { Bus.sysmonOpen = true; }],
        [2500, function () { mon.tab = "Processes"; mon.detailPid = 4242; mon.actMsg = root.bad("NOTICE");
            mon.detail = { ok: true, pid: 4242, name: root.bad("NAME"), user: root.bad("USER"), cmd: root.bad("CMD"), exe: root.bad("EXE"), cwd: root.bad("CWD"), unit: root.bad("UNIT"), reasons: {} };
            rec.openPt = { num: 7, config: "root", date: "2026-12-01 10:00:00", kind: "manual", desc: root.bad("POINT") }; rec.mode = "files"; rec.rel = root.bad("OUTER").replace(/\//g, "|") + "/" + root.bad("INNER").replace(/\//g, "|"); }],
        [1500, function () { root.read("mon", mon); root.read("rec", rec); root.read("tip", tip); root.read("kits", kits);
            var hits = [["lt", "a < b, ALT <i>"], ["amp", "R&D amp"], ["a.b", "xa.b axb"], ["<i>", "x <i> y"], ["zz", "a < b"], ["", "a < b"]];
            root.say("snip", { got: hits.map(function (h) { book.lastQuery = h[0]; return book.markSnip(h[1]); }) }); }],
        [200, function () { Qt.quit(); }]
    ]
"""
# the fix, taken out again
UNDO = {"sysmon/SmProcesses.qml": [("textFormat: Text.PlainText\n", "\n")], "sysmon/SmInfoLine.qml": [("textFormat: Text.PlainText\n", "\n")],
        "sysmon/SmToolTipLite.qml": [("textFormat: Text.PlainText", "")],          # a line of the detail tells all of itself in a hint too (T-0218)
        "sysmon/SmNotice.qml": [("textFormat: Text.PlainText\n", "\n")], "SetButton.qml": [("textFormat: Text.PlainText\n", "\n")],
        "SetField.qml": [("textFormat: Text.PlainText\n", "\n")]}


def tree(work, name, undo=False):
    d = work / name
    shutil.copytree(QS, d, ignore=shutil.ignore_patterns("__pycache__", "*.bak*", ".git", "archive", "tests"))
    for f, pairs in (UNDO if undo else {}).items():
        s = (d / f).read_text()
        for a, b in pairs:
            assert a in s, (f, a)
            s = s.replace(a, b)
        (d / f).write_text(s)
    return d


def words(P, work, undo):
    if undo:
        B.TREE["dir"] = tree(work, "control", True)
    with B.room("words") as w:
        rows, log = B.qml(w, "words", WORDS, 60)
        if not B.got_all(P, rows, ("mon", "rec", "tip", "kits", "snip"), log, "words"):
            return
        got = {k: v for s in ("mon", "rec", "tip", "kits") for k, v in rows[s]["got"].items()}
        fixed = ("CMD", "EXE", "CWD", "UNIT", "NOTICE", "OUTER", "INNER", "BUTTON", "HINT")
        for k in fixed + (() if undo else ("NAME", "USER", "KITTIP")):
            v = got.get(k)
            P.ok(v and (not any(v) if undo else all(v)), "%s: %s" % (k, "drawn as markup without the fix" if undo else "every character is drawn as it is"), got)
        want = ["a &lt; b, A<b>LT</b> &lt;i&gt;", "R&amp;D <b>amp</b>", "x<b>a.b</b> axb", "x <b>&lt;i&gt;</b> y", "a &lt; b", "a &lt; b"]
        P.ok(rows["snip"]["got"] == want, "Reader's search marks the word that was looked for, and never half of a code", rows["snip"]["got"])


def part_words(P, work):
    words(P, work, False)


def part_control(P, work):
    words(P, work, True)


def part_gone(P, work):
    with B.room("gone") as w:
        B.link(w, "python3")
        # the first pass (every screen, at start) takes two seconds, so a screen can go away while it runs
        B.stub(w, "nyxus-monitor-plan", 'case "$*" in *--settle-all*) sleep 2;; esac')
        B.stub(w, "hyprctl", "echo '{\"version\": \"0.56.2\"}'")
        h = S.Hypr(w)
        body = r"""
    property int done: 0
    Connections { target: WinCtl; function onScreensSettled() { root.done++; } }
    property var plan: [
        [function () { return WinCtl._settleInflightAll; }, function () { WinCtl.d("gone DP-2"); }],
        [function () { return root.done === 2; }, function () { root.say("during", { done: root.done }); WinCtl.d("gone DP-2"); WinCtl.d("gone DP-3"); }],
        [function () { return root.done === 3; }, function () { }],
        [1500, function () { root.say("twice", { done: root.done }); }],
        [100, function () { Qt.quit(); }]
    ]
"""
        old = h.dispatch
        h.dispatch = lambda d: h.emit("monitorremoved>>" + d.split(" ")[1]) if d.startswith("gone ") else old(d)
        rows, log = B.qml(w, "gone", body, 45, HYPRLAND_INSTANCE_SIGNATURE=h.sig, NYXUS_BIN_DIR=w / "bin")
        if not B.got_all(P, rows, ("during", "twice"), log, "gone"):
            return
        got = B.calls(w, "nyxus-monitor-plan")
        P.ok(got[:1] == ["nyxus-monitor-plan --apply --settle-all"], "at start every screen is looked at, as before", got)
        P.ok(got[1:] == ["nyxus-monitor-plan --apply --close-gaps"] * 2, "a screen that goes away during a pass is planned after it; two at once are one pass", got)
        P.ok(not re.search(r"WinCtl\.qml.*(Error|undefined)", log), "no script errors", log[-600:])


PARTS = {"words": part_words, "control": part_control, "gone": part_gone}


def main():
    work, bad = pathlib.Path(tempfile.mkdtemp(prefix="t140-")), 0
    try:
        B.TREE["qs"] = B.real("qs")
        if not B.TREE["qs"]:
            print("test_t0140_live: SKIP, Quickshell is not installed")
            return 0
        B.TREE["dir"] = tree(work, "tree")
        for name, fn in PARTS.items():
            if sys.argv[1:] and name not in sys.argv[1:]:
                continue
            P = B.Part(name, name)
            try:
                fn(P, work)
            except Exception:
                P.ok(False, "ran to its end", traceback.format_exc())
            print("== " + name + "\n" + "\n".join(P.rows), flush=True)
            bad += P.bad
    finally:
        shutil.rmtree(work, ignore_errors=True)
    print("test_t0140_live: " + ("FAIL (%d)" % bad if bad else "PASS"))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
