#!/usr/bin/env python3
"""T-0229 r4 (VER-0540): a Photos failure covers nothing — measured in the real pages.

Eight states: albums, folders, people and places, each failing on the first read and failing
after a good read. In every state the failure notice's rectangles must not cross any visible
text, any grid cell, or the map canvas. With content on screen the failure must be the slim
strip (no body paragraph, pushed-down content); with nothing on screen it is the big card.
People never claims "No face data" beside a failure. Red on aea1d9a1, where one centred card
paints over whatever the section already shows.
"""
import fcntl, json, os, pathlib, shutil, subprocess, sys, tempfile

def real(tool):
    # the runner puts TRIPWIRE stand-ins first on PATH; the sealed boot below
    # needs the real cage and qs, and nothing else steps past a stand-in
    import os
    for d in os.environ.get("PATH", "/usr/bin").split(os.pathsep):
        p = os.path.join(d or ".", tool)
        try:
            if os.path.isfile(p) and os.access(p, os.X_OK) and b"TRIPWIRE" not in open(p, "rb").read(256):
                return p
        except OSError:
            pass
    return None


QS = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else pathlib.Path(__file__).resolve().parents[1]).resolve()
BASE = pathlib.Path(os.environ.get("NYX_TEST_TMP", pathlib.Path.home() / ".nyx-test" / "tmp"))
BASE.mkdir(parents=True, exist_ok=True)
RUN = pathlib.Path(tempfile.mkdtemp(prefix="t0826-", dir=BASE))
KEEP = pathlib.Path(os.environ.get("T0826_SHOTS", RUN / "shots")); KEEP.mkdir(parents=True, exist_ok=True)
PROBE = "qs-probe-t0826.qml"

GOOD = {
 "albums": {"ok": True, "albums": [
    {"id": 1, "name": "Trip album", "created": 0, "n": 3, "paths": [], "th": ["", "", "", ""], "from": 0, "to": 0},
    {"id": 2, "name": "Garden", "created": 0, "n": 2, "paths": [], "th": ["", "", "", ""], "from": 0, "to": 0}]},
 "folders": {"ok": True, "folders": [
    {"folder": "/p/Trip 1", "name": "Trip 1", "n": 3, "th": "", "paths": []},
    {"folder": "/p/Trip 2", "name": "Trip 2", "n": 3, "th": "", "paths": []},
    {"folder": "/p/Trip 3", "name": "Trip 3", "n": 1, "th": "", "paths": []}]},
 "people": {"ok": True, "available": True, "people": [
    {"id": 1, "name": "Ana", "faces": 4, "avatar": ""}, {"id": 2, "name": "Ben", "faces": 2, "avatar": ""}]},
 "places": {"ok": True, "places": [
    {"place": "Paris", "country": "France", "n": 9, "last": 0, "first": 0, "lat": 48.85, "lon": 2.35, "cover": "", "th": ""},
    {"place": "Tokyo", "country": "Japan", "n": 5, "last": 0, "first": 0, "lat": 35.68, "lon": 139.69, "cover": "", "th": ""},
    {"place": "Lima", "country": "Peru", "n": 2, "last": 0, "first": 0, "lat": -12.04, "lon": -77.03, "cover": "", "th": ""}],
  "countries": [{"country": "France", "n": 9}, {"country": "Japan", "n": 5}, {"country": "Peru", "n": 2}]},
 "trashlist": {"ok": True, "items": [
    {"id": "m1/holiday.png", "orig": "/p/holiday.png", "stored": "/t/holiday.png", "when": 1766600000, "kind": "photo", "th": "", "ago": 1},
    {"id": "m2/garden.png", "orig": "/p/garden.png", "stored": "/t/garden.png", "when": 1766500000, "kind": "photo", "th": "", "ago": 2}]},
}
VERB = {"trash": "trashlist"}          # the page is called trash, its list call trashlist

STUB = """#!/usr/bin/env python3
import json, os, sys
v = sys.argv[1] if len(sys.argv) > 1 else ""
D = os.path.dirname(os.path.abspath(__file__))
if v == "VERB":
    n = 0
    cf = os.path.join(D, "cnt")
    try: n = int(open(cf).read())
    except Exception: pass
    open(cf, "w").write(str(n + 1))
    if GOODFIRST and n < 1:
        # PAYLOAD is JSON text passed as a string literal; pasting it as Python
        # source turned json's lowercase true into a NameError once
        print(PAYLOAD); sys.exit(0)
    if GOODFIRST:
        # the refresh failure speaks the real helper's language: ok:false AND
        # the empty-but-truthy list (photos-io answers an unreadable library
        # exactly so) - the form that threw kept content away
        print(BADPAYLOAD); sys.exit(0)
    # fail-first states keep the other failure form: the helper dies silently
    sys.exit(1)
sys.exit(1)
"""

BADANSWER = {
 "albums": {"ok": False, "albums": [], "error": "the library could not be read"},
 "folders": {"ok": False, "folders": [], "error": "the library could not be read"},
 "people": {"ok": False, "available": False, "people": [], "error": "the library could not be read"},
 "places": {"ok": False, "places": [], "countries": [], "error": "the library could not be read"},
 "trashlist": {"ok": False, "items": [], "error": "the library could not be read"},
}

PROBE_QML = """// loads TARGET for real, drives one failure flow, logs texts, cells and canvases with rectangles
import Quickshell
import QtQuick
ShellRoot {
    FloatingWindow {
        id: w
        visible: true; implicitWidth: 1100; implicitHeight: 1600
        property int ticks: 0
        property int stage: 0
        PhotosLib { id: plib }
        Loader { id: ld; width: 1100; height: 1600 }
        function rect(it) {
            var p = it.mapToItem(null, 0, 0);
            return [Math.round(p.x), Math.round(p.y), Math.round(it.width), Math.round(it.height)];
        }
        function walk(it, out, f) {
            if (!it || it.visible === false) return;
            // f: inside a tagged failure surface — its own texts, button faces
            // and decorative canvas are the failure's room, not covered content
            f = f || it.objectName === "failSurface";
            if (it.text !== undefined && String(it.text) !== "" && it.width > 0)
                out.push({ k: "T", t: String(it.text), r: w.rect(it), f: f ? 1 : 0 });
            if (String(it).indexOf("CanvasItem") >= 0 && it.width > 2 && it.height > 2)
                out.push({ k: "V", t: "canvas", r: w.rect(it), f: f ? 1 : 0 });
            if (it.cellWidth !== undefined && it.contentItem) {
                for (var c = 0; c < it.contentItem.children.length; ++c) {
                    var d = it.contentItem.children[c];
                    if (d && d.visible && d.width > 8 && d.height > 8)
                        out.push({ k: "C", t: "cell", r: w.rect(d), f: f ? 1 : 0 });
                }
            }
            for (var i = 0; i < it.children.length; ++i) w.walk(it.children[i], out, f);
        }
        Timer {
            interval: 700; running: true; repeat: true
            onTriggered: {
                w.ticks++;
                if (w.ticks === 1) { ld.setSource(Qt.resolvedUrl("TARGET"), { lib: plib WINPROP }); return; }
                if (ld.status === Loader.Error) { console.log("LOADFAIL"); Qt.quit(); return; }
                if (ld.status !== Loader.Ready) { if (w.ticks > 20) { console.log("NEVERREADY"); Qt.quit(); } return; }
                if (w.stage === 0) { w.stage = 1; plib.section = "SECTION"; plib.reload(); return; }
                if (w.stage === 1 && GTF && w.ticks >= 7) { w.stage = 2; plib.reload(); return; }
                if (w.ticks >= 12) {
                    var out = []; w.walk(ld.item, out);
                    console.log("GEO\\u001f" + JSON.stringify(out));
                    if ("SECTION" === "trash") console.log("BIN\\u001f" + JSON.stringify({
                        failed: plib.trashFailed, items: plib.items.length, ids: ld.item.trashIds(plib.paths()).length,
                        menu: ld.item.verbsFor(plib.paths(), 0).filter(function (r) { return !r.separator; }).map(function (r) { return r.label; }) }));
                    // grab an Item, never the window's contentItem (no QML engine under pixman)
                    ld.item.grabToImage(function (res) {
                        console.log(res.saveToFile("SHOT") ? "SHOTOK" : "SHOTSAVEFAIL"); Qt.quit();
                    });
                    w.ticks = -100;
                }
            }
        }
    }
}
"""

TITLES = ("These could not be read", "The places could not be read")
BODIES = ("could not be listed", "could not be drawn from them")
BAD = []

def ok(cond, what):
    print(("  ok   " if cond else "  FAIL ") + what)
    if not cond: BAD.append(what)

def shrink(r, by=2):
    return (r[0] + by, r[1] + by, max(0, r[2] - 2 * by), max(0, r[3] - 2 * by))

def hits(a, b):
    ax, ay, aw, ah = shrink(a); bx, by_, bw, bh = shrink(b)
    return aw > 0 and ah > 0 and bw > 0 and bh > 0 and ax < bx + bw and bx < ax + aw and ay < by_ + bh and by_ < ay + ah

def boot(tag, target, section, gtf, fine=False):
    tree = RUN / ("tree-" + tag); tree.mkdir()
    subprocess.run("tar --exclude=.git --exclude=.claude --exclude='*.bak*' -cf - . | (cd %s && tar -xf -)" % tree,
                   shell=True, cwd=QS, check=True)
    shot = RUN / ("shot-" + tag + ".png")
    (tree / "photos-io.py").write_text(
        STUB.replace("VERB", VERB.get(section, section)).replace("n < 1", "True" if fine else "n < 1").replace("GOODFIRST", "True" if gtf or fine else "False")
            .replace("BADPAYLOAD", repr(json.dumps(BADANSWER[VERB.get(section, section)])))     # BEFORE the plain one:
            .replace("PAYLOAD", repr(json.dumps(GOOD[VERB.get(section, section)]))))            # "PAYLOAD" is inside "BADPAYLOAD"
    (tree / PROBE).write_text(
        PROBE_QML.replace("WINPROP", ", win: w" if "Library" in target else "")   # the full page also wants the window
                 .replace("TARGET", target).replace("SECTION", section)
                 .replace("GTF", "true" if gtf else "false").replace("SHOT", str(shot)))
    h = RUN / ("h-" + tag); r = RUN / ("x-" + tag)
    (h / ".config" / "nyxus").mkdir(parents=True); (h / ".local" / "share").mkdir(parents=True); (h / ".cache").mkdir()
    r.mkdir(); r.chmod(0o700)
    (h / ".config" / "nyxus" / "settings.json").write_text('{"schema_version":5,"look_set":"ice"}')
    env = {"LANG": "C.UTF-8", "QML_XHR_ALLOW_FILE_READ": "1", "PATH": os.environ["PATH"], "HOME": str(h),
           "XDG_RUNTIME_DIR": str(r), "PYTHONDONTWRITEBYTECODE": "1",
           "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/t0826-bus",
           "WLR_BACKENDS": "headless", "WLR_LIBINPUT_NO_DEVICES": "1", "WLR_RENDERER": "pixman",
           "NYXUS_LOOK": "ice", "QT_QPA_PLATFORM": "wayland"}
    cage = real("cage")
    qs = real("qs") or real("quickshell")
    if not cage or not qs:
        print("  FAIL boot: cage or qs is not installed"); sys.exit(1)
    # under run-tests.sh HOME is a scratch folder without .nyx-test: make the
    # folder and honour the runner's own lock path
    lockp = pathlib.Path(os.environ.get("NYX_APPS_LOCK") or os.environ.get("NYX_HEAVY_LOCK")
                or str(pathlib.Path.home() / ".nyx-test" / "apps.lock"))
    lockp.parent.mkdir(parents=True, exist_ok=True)
    with open(lockp, "w") as lk:
        fcntl.flock(lk, fcntl.LOCK_EX)
        p = subprocess.run(["timeout", "-k", "5", "90", cage, "--", qs, "-p", str(tree / PROBE)],
                           env=env, capture_output=True, text=True)
    log = p.stdout + p.stderr
    rows = None
    for l in log.splitlines():
        if "GEO\u001f" in l:
            rows = json.loads(l.split("\u001f", 1)[1])
    if shot.exists():
        shutil.copy(shot, KEEP / (tag + ".png"))
    return rows, log

def judge(tag, rows, content_mark, expect_strip, no_claim=False, no_empty=False, head_fail=False):
    ok(rows is not None, tag + ": the real page loads and answers")
    if rows is None: return
    fail_rects = [x["r"] for x in rows if x.get("f")]
    other = [x for x in rows if not x.get("f")]
    texts = [x["t"] for x in rows if x["k"] == "T"]
    other_texts = [x["t"] for x in other if x["k"] == "T"]
    ok(any(any(t in s for t in TITLES) for s in texts), tag + ": the failure is said")
    ok(bool(fail_rects), tag + ": the failure surface is tagged and walked")
    body_shown = any(any(b in s for b in BODIES) for s in texts)
    if expect_strip:
        ok(not body_shown, tag + ": strip form, no body paragraph over content")
        ok(any(content_mark in s for s in other_texts) or any(x["k"] in ("C", "V") for x in other),
           tag + ": the section's content is still shown")
    else:
        ok(body_shown, tag + ": big card form on an empty stage")
    crossed = [(f, o["k"], o["t"][:20]) for f in fail_rects for o in other if hits(f, o["r"])]
    ok(not crossed, tag + ": the failure covers nothing (%d crossings)" % len(crossed))
    if no_claim:
        ok(not any("No face data" in s or "No named people" in s for s in texts),
           tag + ": no face-data claim beside a failure")
    if no_empty:
        # the counts were never read in these states, so a smart album saying "Empty" is a lie
        ok(not any(s.strip() == "Empty" for s in texts),
           tag + ": no smart album claims Empty while the counts are unread")
    if head_fail:
        ok(any("The people could not be read" in s for s in texts),
           tag + ": the page head says the people could not be read")

def main():
    states = [
        ("albums-ff",  "PhotosCards.qml", "albums",  False, "Smart album", True),
        ("albums-gtf", "PhotosCards.qml", "albums",  True,  "Trip album",  True),
        ("folders-ff", "PhotosCards.qml", "folders", False, "",            False),
        ("folders-gtf","PhotosCards.qml", "folders", True,  "Trip 1",      True),
        ("people-ff",  "PhotosCards.qml", "people",  False, "",            False),
        ("people-gtf", "PhotosCards.qml", "people",  True,  "Ana",         True),
        ("places-ff",  "PhotosMap.qml",   "places",  False, "",            False),
        ("places-gtf", "PhotosMap.qml",   "places",  True,  "9",           True),
        # the whole page: its head must tell the failure, not claim "No face data"
        ("library-people-gtf", "PhotosLibrary.qml", "people", True, "Ana", True),
    ]
    for tag, target, section, gtf, mark, strip in states:
        rows, log = boot(tag, target, section, gtf)
        judge(tag, rows, mark, strip, no_claim=section == "people",
              no_empty=section == "albums", head_fail=tag.startswith("library"))
        ok((KEEP / (tag + ".png")).exists(), tag + ": a picture of the state was saved")
    # Recently Deleted: an old bin may be looked at, and nothing in it can be put back or deleted
    ACTS = ("Put all back", "Delete all", "Put back", "Delete")
    for tag, gtf in (("trash-good", None), ("trash-gtf", True)):
        rows, log = boot(tag, "PhotosLibrary.qml", "trash", bool(gtf), fine=gtf is None)
        ok(rows is not None, tag + ": the real page loads and answers")
        b = [json.loads(l.split("\u001f", 1)[1]) for l in log.splitlines() if "BIN\u001f" in l]
        ok(bool(b), tag + ": the bin answers")
        if rows is None or not b: continue
        b, texts = b[-1], [x["t"] for x in rows if x["k"] == "T"]
        offered = [s for s in texts if s.startswith(ACTS)] + [s for s in b["menu"] if s.startswith(ACTS)]
        ok(b["items"] == 2, tag + ": its two pictures are on screen")
        if gtf is None:
            ok(not b["failed"] and b["ids"] == 2 and any(s.startswith("Put all back") for s in offered) and any(s.startswith("Delete all") for s in offered), tag + ": a good bin can be put back and deleted")
        else:
            ok(b["failed"] and b["ids"] == 0 and not offered, tag + ": an old bin offers no action (%s)" % offered)
            ok(any("Could not be read again" in s for s in texts), tag + ": and it is said that it is old")
            ok("Try again" in texts, tag + ": and Try again is there")
        ok((KEEP / (tag + ".png")).exists(), tag + ": a picture of the state was saved")
    print("test_t0826_photos_overlap: " + ("PASS" if not BAD else "FAIL %d" % len(BAD)))
    return 1 if BAD else 0

try:
    sys.exit(main())
finally:
    shutil.rmtree(RUN, ignore_errors=True)
