#!/usr/bin/env python3
"""T-0229 r3 (VER-0531): failed Photos sections SHOW the failure — cards and map, loaded for real.

photos-io is stubbed per verb: folders, places, people and the main list fail; albums answers empty.
PhotosCards must show "These could not be read" (not "No folders yet", not a blank page — on a50abbd3
the failed card sat INSIDE the folders card and both hid). Then the albums call succeeds and the failed
card must leave with the failure. PhotosMap with failed places must show "The places could not be read",
not "No located pictures" (on a50abbd3 it showed the latter).
"""
import fcntl, os, pathlib, shutil, subprocess, sys, tempfile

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
RUN = pathlib.Path(tempfile.mkdtemp(prefix="t0812-photos-", dir=BASE))
PROBE = "qs-probe-t0812.qml"

STUB_IO = """#!/usr/bin/env python3
import sys, json
v = sys.argv[1] if len(sys.argv) > 1 else ""
if v == "albums":
    print(json.dumps({"ok": True, "albums": []})); sys.exit(0)
sys.exit(1)
"""

PROBE_QML = """// loads TARGET with a PhotosLib whose helper fails, drives SECTIONS, logs visible text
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
        function walk(it, out) {
            if (!it || it.visible === false) return;
            if (it.text !== undefined && String(it.text) !== "") out.push(String(it.text));
            for (var i = 0; i < it.children.length; ++i) walk(it.children[i], out);
        }
        Timer {
            interval: 700; running: true; repeat: true
            onTriggered: {
                w.ticks++;
                if (w.ticks === 1) { ld.setSource(Qt.resolvedUrl("TARGET"), { lib: plib }); return; }
                if (ld.status === Loader.Error) { console.log("LOADFAIL"); Qt.quit(); return; }
                if (ld.status !== Loader.Ready) { if (w.ticks > 20) { console.log("NEVERREADY"); Qt.quit(); } return; }
                if (w.stage === 0) { w.stage = 1; plib.section = "FIRSTSECTION"; plib.reload(); return; }
                var out = []; w.walk(ld.item, out);
                console.log("SHOWN" + w.stage + "\\u001f" + out.join("\\u001f"));
                if (w.stage === 1 && w.ticks >= 7) { SECONDDRIVE }
                if (w.ticks >= 13) Qt.quit();
            }
        }
    }
}
"""

def boot(target, first_section, second_drive):
    tree = RUN / ("tree-" + target[:9]); tree.mkdir()
    subprocess.run("tar --exclude=.git --exclude=.claude --exclude='*.bak*' -cf - . | (cd %s && tar -xf -)" % tree,
                   shell=True, cwd=QS, check=True)
    (tree / "photos-io.py").write_text(STUB_IO)
    (tree / PROBE).write_text(PROBE_QML.replace("TARGET", target)
                              .replace("FIRSTSECTION", first_section).replace("SECONDDRIVE", second_drive))
    h = tree.parent / ("h-" + target[:9]); r = tree.parent / ("x-" + target[:9])
    (h / ".config" / "nyxus").mkdir(parents=True); (h / ".local" / "share").mkdir(parents=True); (h / ".cache").mkdir()
    r.mkdir(); r.chmod(0o700)
    (h / ".config" / "nyxus" / "settings.json").write_text('{"schema_version":5,"look_set":"ice"}')
    env = {"LANG": "C.UTF-8", "QML_XHR_ALLOW_FILE_READ": "1", "PATH": os.environ["PATH"],
           "HOME": str(h), "XDG_RUNTIME_DIR": str(r), "PYTHONDONTWRITEBYTECODE": "1",
           "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/t0812-bus",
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
    return p.stdout + p.stderr

def last(log, stage):
    rows = [l for l in log.splitlines() if ("SHOWN%d\u001f" % stage) in l]
    return rows[-1].split("\u001f")[1:] if rows else None

BAD = []
def ok(cond, what):
    print(("  ok   " if cond else "  FAIL ") + what)
    if not cond: BAD.append(what)

def main():
    log = boot("PhotosCards.qml", "folders", 'w.stage = 2; plib.section = "albums"; plib.reload(); return;')
    t1, t2 = last(log, 1), last(log, 2)
    ok("LOADFAIL" not in log and t1 is not None, "the cards load and speak with the failing helper")
    ok(t1 is not None and any("These could not be read" in t for t in t1), "failed folders SHOW the failure card")
    ok(t1 is not None and not any("No folders yet" in t for t in t1), 'and do not show "No folders yet"')
    ok(t2 is not None and not any("These could not be read" in t for t in t2), "a good albums answer takes the failure card away")
    log2 = boot("PhotosMap.qml", "places", "")
    m1 = last(log2, 1)
    ok("LOADFAIL" not in log2 and m1 is not None, "the map loads and speaks with the failing helper")
    ok(m1 is not None and any("The places could not be read" in t for t in m1), "failed places SHOW the failure face")
    ok(m1 is not None and not any("No located pictures" in t for t in m1), 'and do not show "No located pictures"')
    print("test_t0812_photos_shown: " + ("PASS" if not BAD else "FAIL %d" % len(BAD)))
    return 1 if BAD else 0

try:
    sys.exit(main())
finally:
    shutil.rmtree(RUN, ignore_errors=True)
