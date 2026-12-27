#!/usr/bin/env python3
"""T-0229 r5 (VER-0557): every view of Photos in every state of its read, in the real page.

The whole library page (PhotosLibrary.qml) stands in a sealed window at 900x600 and at 1800x1100. Its helper is a stand-in
that answers each question the way a file says: well, not at all, with "ok": false, with half a list, or so late that nothing
is known yet. Each view (Days, Months, Years, All Photos, Favourites, a folder, a person, a place, an album, albums, folders,
people, places, Recently Deleted) goes: not read yet, first read failed, repaired, failed again, repaired again. Then the
calls that can fail alone (the month cards, the list under them, "On this day") and the searches.

  not read yet     nothing is claimed: no "No pictures yet", no zero
  first failure    said once, with Try again; nothing else is on that place
  failed again     what was there is still there, a slim row over it says it is old; nothing crosses anything
  repaired         no word of a failure left
  a search         never shows the pictures or the months of another one
  a late answer    changes nothing on the page that was opened meanwhile

    test_t0229_photos_states.py [quickshell folder]        T0229_SHOTS=dir keeps the pictures
"""
import concurrent.futures
import fcntl
import json
import os
import pathlib
import shutil
import subprocess
import sys
import tempfile

QS = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else pathlib.Path(__file__).resolve().parents[1]).resolve()
BASE = pathlib.Path(os.environ.get("NYX_TEST_TMP", pathlib.Path.home() / ".nyx-test" / "tmp"))
BASE.mkdir(parents=True, exist_ok=True)
RUN = pathlib.Path(tempfile.mkdtemp(prefix="t0229states-", dir=BASE))
SHOTS = os.environ.get("T0229_SHOTS", "")
PROBE = "qs-probe-t0229s.qml"
SIZES = [(900, 600), (1800, 1100)]


def real(tool):
    # the runner puts stand-ins first on PATH; the sealed window needs the real cage and qs
    for d in os.environ.get("PATH", "/usr/bin").split(os.pathsep):
        p = os.path.join(d or ".", tool)
        try:
            if os.path.isfile(p) and os.access(p, os.X_OK) and b"TRIPWIRE" not in open(p, "rb").read(256):
                return p
        except OSError:
            pass
    return None


# the stand-in: "how" says per question (or "*") one of good, dead, bad, half, slow
STUB = r'''#!/usr/bin/env python3
import json, os, sys, time
D = os.path.dirname(os.path.abspath(__file__))
v = sys.argv[1] if len(sys.argv) > 1 else ""
q = {}
try: q = json.loads(sys.argv[2])
except Exception: pass
how = json.load(open(os.path.join(D, "how.json")))
h = how.get(v, how.get("*", "good"))
say = lambda o: print(json.dumps(o), flush=True)
if v not in ("list", "years", "onthisday", "counts", "albums", "folders", "people", "places", "trashlist", "config"):
    sys.exit(1)
if v == "config":
    say({"ok": True, "config": {"zoom": how.get("zoom", "days"), "tile": 150, "roots": []}}); sys.exit(0)
if h == "slow": time.sleep(60)
if h == "late": time.sleep(1.5)
if h == "dead": sys.exit(1)
if h == "bad":
    say({"ok": False, "error": "locked", "items": [], "months": [], "years": [], "people": [], "available": False,
         "albums": [], "folders": [], "places": [], "countries": []})
    sys.exit(0)
def pics(name, n, day0=1762160400):          # one picture a week, from Monday 3 November 2025 back
    out = []
    for i in range(n):
        t = day0 - i * 7 * 86400
        lt = time.localtime(t)
        out.append(["/p/%s-%d.png" % (name, i), t, 1200, 800, "photo", 0, "", 0, "", "", None, None, 1000, lt.tm_year * 10000 + lt.tm_mon * 100 + lt.tm_mday])
    return out
asked = q.get("q", "")
n = {"": 6, "lisbon": 2, "tokyo": 3}.get(asked, 0)
name = asked or q.get("section", "all")
if v == "list":
    p = pics(name, n)
    say({"head": True, "ok": True, "total": n, "videos": 0, "thumbDir": "/none/"})
    say({"items": p[:max(1, n // 2)]})
    if h == "half": sys.exit(1)
    say({"items": p[max(1, n // 2):]})
    say({"end": True})
elif h == "half": sys.exit(1)
elif v == "years":
    m = {}
    for p in pics(name, n):
        m.setdefault(time.strftime("%Y-%m", time.localtime(p[1])), []).append(p)
    say({"ok": True, "months": [{"ym": k, "n": len(x), "videos": 0, "last": x[0][1], "places": [], "cover": x[:4]} for k, x in sorted(m.items(), reverse=True)]})
elif v == "onthisday":
    say({"ok": True, "years": [{"year": 2025, "ago": 1, "items": pics("memory", 2)}, {"year": 2023, "ago": 3, "items": pics("older", 1)}]})
elif v == "counts":
    say({"ok": True, "all": 6, "photos": 6, "fav": 6, "videos": 0, "places": 3, "placeNames": 3, "screens": 0, "pano": 0, "recent": 6, "hidden": 0,
         "edited": 0, "dupes": 0, "albums": 2, "trash": 2, "size": 6000, "first": 1759136400, "last": 1762160400, "people": True, "roots": ["/p"], "cams": []})
elif v == "albums":
    say({"ok": True, "albums": [{"id": 1, "name": "Trip album", "created": 0, "n": 3, "paths": [], "th": ["", "", "", ""], "from": 0, "to": 0}]})
elif v == "folders":
    say({"ok": True, "folders": [{"folder": "/p/Harbour", "name": "Harbour", "n": 3, "th": "", "paths": []}]})
elif v == "people":
    say({"ok": True, "available": True, "people": [{"id": 1, "name": "Ana", "faces": 4, "avatar": ""}]})
elif v == "places":
    say({"ok": True, "places": [{"place": "Paris", "country": "France", "n": 9, "last": 0, "first": 0, "lat": 48.85, "lon": 2.35, "cover": "", "th": ""}],
         "countries": [{"country": "France", "n": 9}]})
elif v == "trashlist":
    say({"ok": True, "items": [{"id": "m%d/%s.png" % (i, s), "orig": "/p/%s.png" % s, "stored": "/t/%s.png" % s, "when": 1762160400 - i, "kind": "photo", "th": "", "ago": i}
                               for i, s in enumerate(("holiday", "garden"))]})
'''

PROBE_QML = r'''import Quickshell
import Quickshell.Io
import QtQuick
ShellRoot {
    FloatingWindow {
        id: w
        visible: true; implicitWidth: 1280; implicitHeight: 720
        property var steps: STEPS
        property int at: 0
        property int held: 0
        property var lib: null
        property var page: null
        property int shots: 0
        readonly property string dir: "TREE/"
        Component { id: libC; PhotosLib { } }
        Component { id: pageC; PhotosLibrary { } }
        Item { id: stageI; width: 100; height: 100 }
        FileView { id: how; path: w.dir + "how.json"; blockWrites: true; atomicWrites: true }
        function sect(a, b) {
            var x = Math.max(a[0], b[0]), y = Math.max(a[1], b[1]);
            return [x, y, Math.min(a[0] + a[2], b[0] + b[2]) - x, Math.min(a[1] + a[3], b[1] + b[3]) - y];
        }
        // everything that can be seen: words, tiles and cards, each cut to what its frame lets through; f: part of a failure notice
        function walk(it, out, f, clip) {
            if (!it || it.visible === false || it.opacity < 0.02) return;
            f = f || it.objectName === "failSurface";
            var p = it.mapToItem(stageI, 0, 0), r = [p.x, p.y, it.width, it.height];
            if (it.clip === true) clip = w.sect(clip, r);
            var s = w.sect(clip, r);
            if (s[2] > 1 && s[3] > 1) {
                s = s.map(Math.round);
                if (it.text !== undefined && it.font !== undefined && String(it.text).trim() !== "") {
                    // the words, not the box they are allowed to fill
                    var tw = it.contentWidth, th = it.contentHeight, t = s;
                    if (tw !== undefined && th !== undefined) {
                        var dx = it.effectiveHorizontalAlignment === Text.AlignHCenter ? (it.width - tw) / 2 : it.effectiveHorizontalAlignment === Text.AlignRight ? it.width - tw : 0;
                        var dy = it.verticalAlignment === Text.AlignVCenter ? (it.height - th) / 2 : it.verticalAlignment === Text.AlignBottom ? it.height - th : 0;
                        t = w.sect(clip, [p.x + dx, p.y + dy, tw, th]).map(Math.round);
                    }
                    out.push({ k: "T", t: String(it.text), r: t, f: f ? 1 : 0 });
                }
                if (it.objectName === "failSurface") out.push({ k: "F", t: "", r: s, f: 1 });
            }
            for (var i = 0; i < it.children.length; ++i) w.walk(it.children[i], out, f, clip);
        }
        function cards() {
            // the picture tiles and the month cards, from the grid's own rows
            var g = w.page.grid, out = [];
            if (!g || !g.visible || !g.rows) return out;
            var o = g.mapToItem(stageI, 0, 0);
            for (var i = 0; i < g.rows.length; i++) if (g.rows[i].t !== "l") out.push([Math.round(o.x), Math.round(o.y + g.rows[i].y), Math.round(g.width), Math.round(g.rows[i].h)]);
            return out;
        }
        // the rows are laid before their headings are drawn: a state that has to show a word is looked at once the word is there,
        // or when the time is up, and then the word is missing
        function shows(word) {
            var out = [];
            w.walk(w.page, out, false, [0, 0, w.page.width, w.page.height]);
            return out.some(function (x) { return x.k === "T" && x.t.indexOf(word) >= 0; });
        }
        function say(tag) {
            var out = [], l = w.lib;
            w.walk(w.page, out, false, [0, 0, w.page.width, w.page.height]);
            console.log("SAY\u001f" + JSON.stringify({ tag: tag, zoom: l.zoom, seen: out, rows: w.cards(), size: [w.page.width, w.page.height], items: l.items.map(function (x) { return x[0]; }),
                months: l.months.map(function (m) { return m.cover[0][0] + " " + m.ym; }), acts: l.section === "trash" ? w.page.trashIds(l.paths()).length : -1,
                menu: l.section === "trash" && l.items.length ? w.page.verbsFor(l.paths(), 0).filter(function (r) { return !r.separator; }).map(function (r) { return r.label; }) : [] }));
        }
        function step() {
            var s = w.steps[w.at];
            if (!s) { console.log("ENDED"); Qt.quit(); return; }
            if (s.op === "new") {
                if (w.page) { w.page.destroy(); w.lib.destroy(); }
                stageI.width = s.w; stageI.height = s.h;
                w.lib = libC.createObject(w);
                w.page = pageC.createObject(stageI, { lib: w.lib, win: w, width: s.w, height: s.h });
            } else if (s.op === "how") {
                how.setText(JSON.stringify(s.how));
            } else if (s.op === "open") {
                w.lib.query = "";
                if (s.zoom) w.lib.zoom = s.zoom;
                w.lib.open(s.sec, s.arg || ({}));
            } else if (s.op === "again") w.lib.reload();
            else if (s.op === "search") w.lib.search(s.q);
            else if (s.op === "zoom") w.page.setZoom(s.zoom);
            else if (s.op === "wait") { if (w.held < s.n) { w.held++; return; } w.held = 0; }
            else if (s.op === "say") {
                // the answers are in (or can not come), and the page has settled
                var g = w.page.grid;
                if (!s.now && w.held < 60 && (w.held < 5 || w.lib.busy === true || w.lib.loading || g && g.laying || s.mark && !w.shows(s.mark))) { w.held++; return; }
                if (s.now && w.held < 6) { w.held++; return; }
                w.held = 0;
                w.say(s.tag);
                if (s.shot.length) { w.shots++; w.page.grabToImage(function (res) { res.saveToFile(s.shot); w.shots--; }); }
            }
            w.at++;
        }
        Timer { interval: 130; running: true; repeat: true; onTriggered: if (w.shots === 0) w.step() }
    }
}
'''

GOOD, DEAD, BAD, HALF, SLOW = ({"*": x} for x in ("good", "dead", "bad", "half", "slow"))
GRID = [  # name, section, arg, zoom, a word that is only there with the content
    ("days", "all", {}, "days", "November"), ("months", "all", {}, "months", "November"), ("years", "all", {}, "years", "2025"),
    ("allphotos", "all", {}, "all", "November"), ("favourites", "fav", {}, "days", "November"),
    ("folder", "folder", {"folder": "/p/Harbour", "name": "Harbour"}, "days", "November"),
    ("person", "person", {"person": 1, "name": "Ana"}, "days", "November"),
    ("place", "place", {"section": "places", "place": "Paris", "country": "France"}, "days", "November"),
    ("album", "album", {"album": 1, "name": "Trip album"}, "days", ""), ("bin", "trash", {}, "days", ""),
]
LISTS = [("albums", "albums", "Trip album"), ("folders", "folders", "Harbour"), ("people", "people", "Ana"), ("places", "places", "Paris")]
CLAIMS = ("No pictures yet", "No favourites yet", "Nothing added lately", "Nothing matches", "This album is empty", "Recently Deleted is empty", "Nothing here",
          "No located pictures", "No folders yet", "No named people", "No face data", "Import pictures", "Your pictures, by the day")
ZEROS = ("0 photos", "0 albums", "0 folders", "0 places", "0 people", "0 items", "Empty")
FAILED = ("could not be read",)
ACTS = ("Put all back", "Delete all", "Put back", "Delete")
BADS = []


def ok(cond, what):
    print(("  ok   " if cond else "  FAIL ") + what)
    if not cond:
        BADS.append(what)


def script(W, H, shots):
    out = [{"op": "how", "how": SLOW}]

    def start(sec, arg, zoom, how):
        # a fresh library and page; the view that was saved last time is the one that is walked
        return [{"op": "how", "how": dict(how, zoom=zoom)}, {"op": "new", "w": W, "h": H}, {"op": "open", "sec": sec, "arg": arg, "zoom": zoom}]

    def now(how, zoom="days"):
        return {"op": "how", "how": dict(how, zoom=zoom)}

    def say(tag, now=False, shot=True, mark=""):
        out.append({"op": "say", "tag": tag, "now": now, "mark": mark, "shot": f"{shots}/{W}x{H}-{tag}.png" if shot else ""})
    # an unread view is walked in a fresh library and page: nothing is left over from the view before it
    for name, sec, arg, zoom, mark in GRID + [(n, s, {}, "days", w) for n, s, w in LISTS]:
        out += start(sec, arg, zoom, SLOW)
        say(name + ".unread", now=True, shot=False)
        # a fresh pair again: the slow answers of the last one are still under way
        out += start(sec, arg, zoom, DEAD)
        say(name + ".first")
        out += [now(GOOD, zoom), {"op": "again"}]
        say(name + ".good", shot=False, mark=mark)
        out += [now(BAD if W == 900 else HALF, zoom), {"op": "again"}]
        say(name + ".again", mark=mark)
        out += [now(GOOD, zoom), {"op": "again"}]
        say(name + ".repaired", shot=False, mark=mark)
    # calls that fail alone
    for zoom in ("months", "years"):
        out += start("all", {}, zoom, {"*": "good", "years": "dead"})
        say("only-cards-" + zoom + ".first")
        out += start("all", {}, zoom, {"*": "good", "list": "dead"})
        say("only-list-" + zoom + ".first")
    out += start("all", {}, "days", {"*": "good", "onthisday": "dead"})
    say("only-memories.first", mark="November")
    out += start("all", {}, "days", {"*": "good", "list": "dead"})
    say("memories-alone.first")
    # searches: Days and Months, the second one with a dead helper, then the search taken away
    for zoom in ("days", "months", "years"):
        out += start("all", {}, zoom, GOOD) + [{"op": "search", "q": "lisbon"}]
        say(f"search-{zoom}.good", shot=False)
        out += [now(DEAD, zoom), {"op": "again"}]
        say(f"search-{zoom}.again")
        out += [{"op": "search", "q": "tokyo"}]
        say(f"search-{zoom}.other")
        out += [{"op": "search", "q": ""}]
        say(f"search-{zoom}.cleared")
        out += [now(GOOD, zoom), {"op": "again"}]
        say(f"search-{zoom}.repaired", shot=False)
    # an answer that comes after its page was left: the library's list in the bin, the bin's in the library, one search's in another
    for tag, late, first, then in (("late-list-in-bin", "list", {"op": "open", "sec": "all", "zoom": "days"}, {"op": "open", "sec": "trash"}),
                                   ("late-bin-in-library", "trashlist", {"op": "open", "sec": "trash"}, {"op": "open", "sec": "all", "zoom": "days"})):
        out += [{"op": "how", "how": {"*": "good", late: "late"}}, {"op": "new", "w": W, "h": H}, first, {"op": "wait", "n": 2}, then, {"op": "wait", "n": 20}]
        say(tag + ".good", shot=False)
    return out


def boot(W, H):
    tree = RUN / f"tree-{W}"
    tree.mkdir()
    subprocess.run("tar --exclude=.git --exclude=.claude --exclude='*.bak*' --exclude=__pycache__ -cf - . | (cd %s && tar -xf -)" % tree, shell=True, cwd=QS, check=True)
    (tree / "photos-io.py").write_text(STUB)
    (tree / "how.json").write_text("{}")
    shots = pathlib.Path(SHOTS or RUN / "shots")
    shots.mkdir(parents=True, exist_ok=True)
    (tree / PROBE).write_text(PROBE_QML.replace("STEPS", json.dumps(script(W, H, shots))).replace("TREE", str(tree)))
    h, r = RUN / f"h-{W}", RUN / f"x-{W}"
    (h / ".config" / "nyxus").mkdir(parents=True)
    (h / ".local" / "share").mkdir(parents=True)
    (h / ".cache").mkdir()
    r.mkdir()
    r.chmod(0o700)
    (h / ".config" / "nyxus" / "settings.json").write_text('{"schema_version":5,"look_set":"ice"}')
    env = {"LANG": "C.UTF-8", "TZ": "UTC", "PATH": os.environ["PATH"], "HOME": str(h), "XDG_RUNTIME_DIR": str(r), "PYTHONDONTWRITEBYTECODE": "1",
           "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/t0229-bus", "WLR_BACKENDS": "headless", "WLR_LIBINPUT_NO_DEVICES": "1", "WLR_RENDERER": "pixman",
           "NYXUS_LOOK": "ice", "QT_QPA_PLATFORM": "wayland"}
    cage, qs = real("cage"), real("qs") or real("quickshell")
    try:
        p = subprocess.run(["timeout", "-k", "5", "280", cage, "--", qs, "-p", str(tree / PROBE)], env=env, capture_output=True, text=True)
    finally:
        subprocess.run(["pkill", "-f", str(tree / "photos-io.py")])           # the slow answers
    log = p.stdout + p.stderr
    said = {}
    for line in log.splitlines():
        if "SAY\u001f" in line:
            j = json.loads(line.split("\u001f", 1)[1])
            said[j["tag"]] = j
    ended = "ENDED" in log
    if not ended:
        print("\n".join(log.splitlines()[-25:]))
    noise = [x for x in log.splitlines() if ("TypeError" in x or "ReferenceError" in x or "Binding loop" in x) and "Photos" in x]
    return said, ended, noise


def cross(a, b, by=2):
    x = max(a[0], b[0]) + by
    y = max(a[1], b[1]) + by
    return x < min(a[0] + a[2], b[0] + b[2]) - by and y < min(a[1] + a[3], b[1] + b[3]) - by


def judge(S, tag, state, mark, W, claim_ok=False):
    name = f"{W} {tag}"
    s = S.get(tag)
    if s is None:
        ok(False, f"{name}: the page was seen in this state")
        return None
    T = [x for x in s["seen"] if x["k"] == "T"]
    words = [x["t"] for x in T]
    told = [w for w in words if any(f in w.lower() for f in FAILED)]
    claims = [w for w in words if any(w.startswith(c) for c in CLAIMS) or any(w == z or w.startswith(z + " ") for z in ZEROS)]
    notices = [x["r"] for x in s["seen"] if x["k"] == "F"]
    if state == "unread":
        ok(not told and not claims, f"{name}: nothing is claimed before the first answer {told + claims}")
        return s
    if state in ("good", "repaired"):
        ok(not told and not notices, f"{name}: no word of a failure {told}")
        ok(not mark or any(mark in w for w in words), f"{name}: its content is there")
        return s
    ok(told != [] and len(notices) == 1, f"{name}: the failure is said, in one notice ({len(notices)}) {told}")
    if tag == "albums.again":                     # the counts of the good read before it: there really are no videos and no screenshots
        claims = [c for c in claims if c != "Empty"]
    ok(not claims, f"{name}: and nothing is called empty {claims}")
    ok(sum(w == "Try again" for w in words) == 1, f"{name}: with one Try again")
    outside = [x for x in T if not x["f"]]
    hit = [x["t"][:24] for x in outside for n in notices if cross(x["r"], n)]
    hit += ["a row of pictures" for r in s["rows"] for n in notices if cross(r, n)]
    pairs = [(a["t"][:20], b["t"][:20]) for i, a in enumerate(T) for b in T[i + 1:] if cross(a["r"], b["r"]) and a["t"] != b["t"]]
    ok(not hit and not pairs, f"{name}: nothing is drawn over anything {hit[:4]} {pairs[:4]}")
    inside = [n for n in notices if n[0] >= 0 and n[1] >= 0 and n[0] + n[2] <= s["size"][0] + 1 and n[1] + n[3] <= s["size"][1] + 1]
    ok(len(inside) == len(notices), f"{name}: the notice is whole inside the window")
    return s


def walks():
    """Both windows at the same time, each in a cage, a home and a stand-in of its own: one after the other they passed
    the runner's 300 seconds on the slower computer."""
    if not real("cage") or not (real("qs") or real("quickshell")):
        print("  FAIL cage or qs is not installed")
        sys.exit(1)
    lockp = pathlib.Path(os.environ.get("NYX_HEAVY_LOCK") or str(pathlib.Path.home() / ".nyx-test" / "heavy.lock"))
    lockp.parent.mkdir(parents=True, exist_ok=True)
    with open(lockp, "w") as lk:
        fcntl.flock(lk, fcntl.LOCK_EX)
        with concurrent.futures.ThreadPoolExecutor(len(SIZES)) as pool:
            return list(pool.map(lambda s: boot(*s), SIZES))


def main():
    for (W, H), (S, ended, noise) in zip(SIZES, walks()):
        ok(ended, f"{W}: the walk came to its end")
        ok(not noise, f"{W}: the page runs without an error {noise[:2]}")
        for name, sec, arg, zoom, mark in GRID + [(n, x, {}, "", w) for n, x, w in LISTS]:
            grid = bool(zoom)
            judge(S, name + ".unread", "unread", mark, W)
            a = judge(S, name + ".first", "first", mark, W)
            if a and grid:
                ok(not a["items"] and not a["months"], f"{W} {name}.first: no pictures of anything else are there")
            g = judge(S, name + ".good", "good", mark, W)
            k = judge(S, name + ".again", "again", mark, W)
            if g and k:
                if grid:
                    n = 2 if sec == "trash" else 6
                    ok(len(g["items"]) == n and k["items"] == g["items"] and k["months"] == g["months"], f"{W} {name}.again: what was there is still there ({len(k['items'])})")
                    ok(any("This is how it was before" in x["t"] for x in k["seen"]), f"{W} {name}.again: and it is said that it is old")
                ok(not mark or any(mark in x["t"] for x in k["seen"]), f"{W} {name}.again: its content is still shown")
                if sec == "trash":
                    offered = [x["t"] for x in k["seen"] if x["t"].startswith(ACTS)] + [m for m in k["menu"] if m.startswith(ACTS)]
                    ok(k["acts"] == 0 and not offered, f"{W} bin.again: nothing in an old bin can be put back or deleted {offered}")
                    ok(g["acts"] == 2 and any(m.startswith("Put back") for m in g["menu"]), f"{W} bin.good: a bin that was read can be")
            r = judge(S, name + ".repaired", "repaired", mark, W)
            if r and zoom:
                ok(r["zoom"] == zoom, f"{W} {name}: it was walked in its own view ({r['zoom']})")
                ok(zoom not in ("months", "years") or r["months"], f"{W} {name}: with its cards")
        for zoom in ("months", "years"):
            s = judge(S, f"only-cards-{zoom}.first", "first", "", W)
            if s:
                ok(any(x["t"] == "Days" for x in s["seen"]), f"{W} only-cards-{zoom}: the way to Days, which was read, is there")
            s = judge(S, f"only-list-{zoom}.first", "first", "", W)
            if s:
                ok(len(s["months"]) > 0 and not any("how it was before" in x["t"] for x in s["seen"]), f"{W} only-list-{zoom}: the cards that were read are there, and not called old")
        judge(S, "only-memories.first", "first", "November", W)
        s = judge(S, "memories-alone.first", "first", "", W)
        if s:
            ok(not any("year ago" in x["t"] or "years ago" in x["t"] for x in s["seen"]), f"{W} memories-alone: no memories over a list that is not there")
        for zoom in ("days", "months", "years"):
            t = f"search-{zoom}"
            judge(S, t + ".good", "good", "", W)
            for at, own in (("again", "lisbon"), ("other", None), ("cleared", None)):
                s = judge(S, f"{t}.{at}", "first", "", W)
                if s:
                    all_ = s["items"] + s["months"]
                    ok(all(own and own in x for x in all_) and (own is None or all_), f"{W} {t}.{at}: only this search's own pictures, or none {all_[:2]}")
            s = judge(S, t + ".repaired", "repaired", "", W)
            if s:
                ok(len(s["items"]) == 6, f"{W} {t}.repaired: the whole library is back")
        for tag, start, n in (("late-list-in-bin", "/t/", 2), ("late-bin-in-library", "/p/", 6)):
            s = judge(S, tag + ".good", "good", "", W)
            if s:
                ok(len(s["items"]) == n and all(x.startswith(start) for x in s["items"]), f"{W} {tag}: only this page's own pictures {s['items'][:2]}")
    print("test_t0229_photos_states: " + ("PASS" if not BADS else "FAIL %d" % len(BADS)))
    return 1 if BADS else 0


try:
    sys.exit(main())
finally:
    shutil.rmtree(RUN, ignore_errors=True)
