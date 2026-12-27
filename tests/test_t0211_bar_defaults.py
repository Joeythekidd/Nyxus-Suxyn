#!/usr/bin/env python3
"""T-0211: a new install starts with the owner's bar settings, and every copy of those six defaults agrees.

A default is written in up to four places: the adapter in Prefs.qml (what the desktop uses), the fallback in the
property beside it, the fallback in Settings > Appearance, and the slider's own default. If one of them is left behind,
the page shows one thing and the bar does another. The sixth, bar_quiet, has one copy, in Bar.qml, and no row on the page;
tests/test_t0156_quiet_bar_hover.py runs the real bar with it.

  1. words   every copy, read from the files, is the number below; each sits on its slider's steps
  2. teeth   each copy is put back to its 1.0 value in memory, one at a time, and part 1 must name exactly that one
  3. live    the real Prefs.qml, SettingsStore.qml and SetPageAppearance.qml in the real Quickshell (offscreen), with
             their own HOME: a new install; a file that holds the 1.0 defaults; a file with other choices; a file with
             empty values. A stored value wins, "Reset Appearance" brings the new defaults, and its card goes away

The run is sealed: its own HOME and runtime folder, no session bus, no system bus. Without `qs` part 3 is SKIPPED
(exit 77) after parts 1 and 2 have given their verdict.

Run: PYTHONDONTWRITEBYTECODE=1 python3 -B tests/test_t0211_bar_defaults.py     (exit 0 = PASS)
"""
import json, os, pathlib, re, shutil, subprocess, sys, tempfile

repo = pathlib.Path(__file__).resolve().parent.parent
QS = repo / "quickshell"
# strength and size: T-0278, his choice of the same evening on the live bar ("show a little more but not where it takes over everything")
NEW = {"bar_swirl_air": "open", "bar_fog_speed": 0.4, "swirl_intensity": 1.4, "bar_viz_strength": 1.5, "bar_viz_size": 1.6}
OLD = {"bar_swirl_air": "off", "bar_fog_speed": 1.0, "swirl_intensity": 1.0, "bar_viz_strength": 1.35, "bar_viz_size": 1.8}
QUIET = {"bar_quiet": ("always", "quiet")}                           # new, old: read by Bar.qml alone, so not in part 3
bad = 0
def ok(cond, msg):
    global bad
    print(("  ok   " if cond else "FAIL ") + msg)
    if not cond: bad += 1

# where each copy is: (file, setting, what it is, the pattern; group 1 is the value)
NUM = r"(\d+(?:\.\d+)?)"
PLACES = [("Prefs.qml", "bar_swirl_air", "adapter", r'\n\s*property string bar_swirl_air: "(\w+)"')]
PLACES += [("Prefs.qml", k, "adapter", r"\n\s*property real %s: %s\b" % (k, NUM)) for k in ("bar_fog_speed", "swirl_intensity", "bar_viz_strength", "bar_viz_size")]
PLACES += [("Prefs.qml", "bar_fog_speed", "fallback", r"Number\(adapter\.bar_fog_speed\) \|\| %s\)" % NUM)]
PLACES += [("Prefs.qml", k, "fallback", r"Number\(adapter\.%s\) : %s\)" % (k, NUM)) for k in ("bar_viz_strength", "bar_viz_size")]
PLACES += [("SetPageAppearance.qml", k, "page fallback", r'SettingsStore\.numberValue\("%s", %s\)' % (k, NUM)) for k in ("swirl_intensity", "bar_fog_speed")]
PLACES += [("SetPageAppearance.qml", k, "slider default", r'key: "%s"\n[^}]*?defaultValue: %s\b' % (k, NUM)) for k in ("bar_viz_strength", "bar_viz_size")]
PLACES += [("Bar.qml", "bar_quiet", "fallback", r'SettingsStore\.stringValue\("bar_quiet", "(\w+)"\)')]
new_of = dict(NEW, bar_quiet=QUIET["bar_quiet"][0]); old_of = dict(OLD, bar_quiet=QUIET["bar_quiet"][1])

def wrong(files):
    """The copies that are not the new default: ["file: setting (what)"]."""
    out = []
    for f, key, what, pat in PLACES:
        found = re.findall(pat, files[f])
        want = new_of[key]
        if len(found) != 1 or (found[0] if isinstance(want, str) else float(found[0])) != want:
            out.append("%s: %s (%s)" % (f, key, what))
    return out

files = {f: (QS / f).read_text(encoding="utf-8") for f in ("Prefs.qml", "SetPageAppearance.qml", "Bar.qml")}
print("1. every copy of the six defaults")
gone = wrong(files)
ok(not gone, "%d copies, all the new default%s" % (len(PLACES), "" if not gone else "; NOT: " + ", ".join(gone)))
for key in ("bar_viz_strength", "bar_viz_size"):
    m = re.search(r'key: "%s"\n[^}]*?from: %s; to: %s; snap: %s;' % (key, NUM, NUM, NUM), files["SetPageAppearance.qml"])
    lo, hi, snap = (float(x) for x in m.groups()) if m else (0, 0, 1)
    steps = (NEW[key] - lo) / snap
    ok(m is not None and lo <= NEW[key] <= hi and abs(steps - round(steps)) < 1e-6, "%s %s is on its slider's steps (%s to %s by %s)" % (key, NEW[key], lo, hi, snap))
page = files["SetPageAppearance.qml"]
ok("standard amount of paint" not in page and "standard speed" not in page, "no sentence on the page calls 1.0 the standard any more")
ok('"bar_swirl_air"' not in page, "bar_swirl_air has no row and is not reset from the page")

print("2. one copy put back to 1.0's value: part 1 must see it")
for f, key, what, pat in PLACES:
    m = re.search(pat, files[f])
    if not m: ok(False, "%s: %s (%s) was not found" % (f, key, what)); continue
    back = dict(files); back[f] = files[f][:m.start(1)] + str(old_of[key]) + files[f][m.end(1):]
    ok(wrong(back) == ["%s: %s (%s)" % (f, key, what)], "%s: %s (%s) back to %s is caught" % (f, key, what, old_of[key]))

# Under scripts/run-tests.sh the first `qs` on PATH may be a stand-in that only prints TRIPWIRE. This run is sealed, so it
# takes the real program by full path; PATH goes to the shell under test untouched.
def real(tool):
    for d in os.environ.get("PATH", "/usr/bin").split(os.pathsep):
        p = os.path.join(d or ".", tool)
        try:
            if os.path.isfile(p) and os.access(p, os.X_OK) and b"TRIPWIRE" not in open(p, "rb").read(256): return p
        except OSError: pass
    return None

BODY = """import Quickshell
import QtQuick
ShellRoot {
    id: root
    function find(test) {
        var hit = null;
        function walk(o, d) {
            if (!o || hit || d > 70) return;
            if (test(o)) { hit = o; return; }
            var kids = o.children || [];
            for (var i = 0; i < kids.length; i++) walk(kids[i], d + 1);
            if (o.contentItem && o.contentItem !== o) walk(o.contentItem, d + 1);
        }
        walk(page, 0); return hit;
    }
    function row(title) { return root.find(function (o) { return o.title !== undefined && o.sub !== undefined && String(o.title) === title; }); }
    function choice(first) { return root.find(function (o) { return o.options !== undefined && o.options.length === 3 && o.options[0].value === first && o.chosen !== undefined
                                                                    && o.options[2].value !== "lively"; }); }
    function slider(key) { return root.find(function (o) { return o.key === key && o.snap !== undefined; }); }
    readonly property var card: root.find(function (o) { return o.setCount !== undefined && o.keys !== undefined; })
    function read(step) {
        var a = root.slider("bar_viz_strength"), b = root.slider("bar_viz_size");
        console.log("T211 " + JSON.stringify({ step: step,
            prefs: { bar_swirl_air: Prefs.barSwirlAir, bar_fog_speed: Prefs.barFogSpeed, swirl_intensity: Prefs.swirlIntensity, bar_viz_strength: Prefs.barVizStrength, bar_viz_size: Prefs.barVizSize },
            page: { swirl_intensity: page.paintStrength, bar_fog_speed: page.fogSpeed, bar_viz_strength: a ? a.value : null, bar_viz_size: b ? b.value : null },
            strength: root.choice("soft") ? root.choice("soft").value : null, speed: root.choice("slow") ? root.choice("slow").value : null,
            subs: [root.row("Paint strength") ? root.row("Paint strength").sub : null, root.row("Swirl speed") ? root.row("Swirl speed").sub : null],
            count: root.card ? root.card.setCount : null, reset: root.card ? root.card.visible : null }));
    }
    SetPageAppearance { id: page; width: 1000 }
    property var plan: [
        [3000, function () { root.read("start"); if (root.card) SettingsStore.clearValues(root.card.keys); }],
        [2500, function () { root.read("reset"); }],
        [200,  function () { Qt.quit(); }]
    ]
    property int at: 0
    Timer { id: step; interval: root.plan[0][0]; running: true
        onTriggered: { var p = root.plan[root.at]; p[1](); root.at++; if (root.at < root.plan.length) { step.interval = root.plan[root.at][0]; step.start(); } } }
}
"""

def run(qs, stored):
    """One sealed run on a home whose settings.json holds `stored` (None = no file). ({step: reading}, the file afterwards, the log)."""
    work = pathlib.Path(tempfile.mkdtemp(prefix="t211-"))
    try:
        tree = work / "tree" / "quickshell"
        shutil.copytree(QS, tree, ignore=shutil.ignore_patterns("__pycache__", "*.bak*", ".git"))
        (tree / "zz_t0211.qml").write_text(BODY, encoding="utf-8")
        home = work / "h"; f = home / ".config/nyxus/settings.json"
        f.parent.mkdir(parents=True); (work / "r").mkdir(mode=0o700); (work / "bin").mkdir()
        if stored is not None: f.write_text(json.dumps(dict({"schema_version": 5}, **stored)))
        for tool in ("hyprctl", "udevadm", "nyxus-sound", "nyxus-brightness", "nyxus-lyrics"):      # silent stand-ins: nothing here may hear or change this machine
            (work / "bin" / tool).write_text("#!/bin/sh\nexit 0\n"); (work / "bin" / tool).chmod(0o755)
        env = {"PATH": "%s%s%s" % (work / "bin", os.pathsep, os.environ.get("PATH", "/usr/bin")), "LANG": "C.UTF-8", "HOME": str(home), "NYXUS_LANG": "en",
               "XDG_RUNTIME_DIR": str(work / "r"), "QT_QPA_PLATFORM": "offscreen", "PYTHONDONTWRITEBYTECODE": "1",
               "NYXUS_LOOK_SOCK": str(work / "no-look.sock"), "NYXUS_LOOK_FILE": str(work / "no-look-state" / "look"),
               "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/bus", "DBUS_SESSION_BUS_ADDRESS": "unix:path=/nonexistent/bus"}
        r = subprocess.run(["timeout", "-k", "5", "90", qs, "-p", str(tree / "zz_t0211.qml")], env=env, capture_output=True, text=True)
        log = re.sub(r"\x1b\[[0-9;]*m", "", r.stdout + r.stderr)
        after = json.loads(f.read_text()) if f.is_file() else {}
    finally:
        shutil.rmtree(work, ignore_errors=True)
    return {d["step"]: d for d in (json.loads(m) for m in re.findall(r"T211 (\{.*\})", log))}, after, log

def same(got, want): return all(got.get(k) == v if isinstance(v, str) else got.get(k) is not None and abs(got[k] - v) < 1e-9 for k, v in want.items())
ROWS = {k: v for k, v in NEW.items() if k != "bar_swirl_air"}        # what the page has a row for

qs = real("qs")
if not qs:
    print("3. SKIPPED: qs is not installed")
    print("\ntest_t0211_bar_defaults: %s" % ("SKIPPED (parts 1 and 2 pass)" if not bad else "FAIL (%d)" % bad))
    sys.exit(1 if bad else 77)

print("3. the real page and the real Prefs")
other = {"bar_swirl_air": "fog", "bar_fog_speed": 0.65, "swirl_intensity": 0.6, "bar_viz_strength": 1.0, "bar_viz_size": 2.5}
for name, stored, prefs, picked, count, air in (
        ("a new install, no settings file", None, NEW, ("bold", "slow"), 0, "open"),
        ("a file that holds 1.0's defaults", OLD, OLD, ("shipped", "standard"), 4, "off"),
        ("a file with other choices", other, other, ("soft", "gentle"), 4, "fog"),
        ("a file whose five values are empty (null)", {k: None for k in NEW}, NEW, ("bold", "slow"), 0, "open")):
    print("   " + name)
    rows, after, log = run(qs, stored)
    if set(rows) != {"start", "reset"}:
        ok(False, "both readings came back (got %s)\n%s" % (sorted(rows), log[-1800:])); continue
    a, b = rows["start"], rows["reset"]
    ok(same(a["prefs"], prefs), "the desktop uses %s" % a["prefs"])
    ok(same(a["page"], {k: prefs[k] for k in ROWS}), "the page shows the same numbers")
    ok((a["strength"], a["speed"]) == picked, "the page has %s and %s picked (%s)" % (a["strength"], a["speed"], a["subs"]))
    ok(a["count"] == count and a["reset"] is (count > 0), "the Reset card counts %s and is %s" % (a["count"], "shown" if a["reset"] else "not shown"))
    ok(same(b["prefs"], dict(ROWS, bar_swirl_air=air)) and same(b["page"], ROWS) and (b["strength"], b["speed"]) == ("bold", "slow"),
       "after Reset Appearance: the new defaults, and the open top as it was set (%s)" % b["prefs"])
    ok(b["count"] == 0 and b["reset"] is False and not [k for k in ROWS if after.get(k) is not None], "and the Reset card is gone; the file holds none of the four")

print("\ntest_t0211_bar_defaults: %s" % ("PASS" if not bad else "FAIL (%d)" % bad))
sys.exit(1 if bad else 0)
