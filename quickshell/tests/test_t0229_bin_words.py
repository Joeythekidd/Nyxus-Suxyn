#!/usr/bin/env python3
"""T-0229: what Photos says when a picture of Recently Deleted is not put back, or not deleted.

The real PhotosLib.qml with the real photos-io.py in a scratch home, its notice drawn by the real PhotosNotice.qml in a sealed window.
A picture whose drive is out was called "changed" although nothing had changed. Now the true reason is said, for one picture as a
sentence and for several with their numbers; and the notice stays inside a narrow window.

    test_t0229_bin_words.py [quickshell folder]        T0229_SHOTS=dir keeps the pictures
"""
import fcntl, json, os, pathlib, shutil, struct, subprocess, sys, tempfile, zlib

QS = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else pathlib.Path(__file__).resolve().parents[1]).resolve()
BASE = pathlib.Path(os.environ.get("NYX_TEST_TMP", pathlib.Path.home() / ".nyx-test" / "tmp"))
BASE.mkdir(parents=True, exist_ok=True)
RUN = pathlib.Path(tempfile.mkdtemp(prefix="t0229words-", dir=BASE))
SHOTS = os.environ.get("T0229_SHOTS", "")
BAD = []


def ok(c, what, more=""):
    print(("  ok   " if c else "  FAIL ") + what + ("" if c else "   " + str(more)[:400]))
    if not c:
        BAD.append(what)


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


def png(shade):
    def part(k, d):
        return struct.pack(">I", len(d)) + k + d + struct.pack(">I", zlib.crc32(k + d))
    return b"\x89PNG\r\n\x1a\n" + part(b"IHDR", struct.pack(">IIBBBBB", 8, 8, 8, 0, 0, 0, 0)) + part(b"IDAT", zlib.compress((b"\0" + bytes([shade]) * 8) * 8)) + part(b"IEND", b"")


PROBE = r"""
import QtQuick
import QtQuick.Window
import Quickshell
ShellRoot {
    FloatingWindow {
        id: w
        implicitWidth: 1280; implicitHeight: 720
        color: "#101014"
        property var steps: STEPS
        property int at: 0
        property int held: 0
        property string said: ""
        property bool asked: false
        Item {
            id: stage
            width: 420; height: 300
            Rectangle { anchors.fill: parent; color: "#101014" }
            PhotosNotice { id: note; text: w.said; anchors.horizontalCenter: parent.horizontalCenter; anchors.bottom: parent.bottom; anchors.bottomMargin: Theme.s6 }
        }
        PhotosLib { id: lib; onNotice: function (t) { w.said = t; } }
        // the entries as the bin lists them now, by the names they had
        function ids(names) { return names.map(function (n) { for (var i = 0; i < lib.items.length; i++) if (String(lib.items[i][17]).split("/")[1] === n) return lib.items[i][17]; return "gone/" + n; }); }
        Timer {
            interval: 120; running: true; repeat: true
            onTriggered: {
                var s = w.steps[w.at];
                if (!s) { console.log("ENDED"); Qt.quit(); return; }
                if (!w.asked) {
                    if (w.at === 0 && lib.section !== "trash") { lib.open("trash"); return; }
                    if ((lib.busy === true || lib.loading || lib.items.length === 0) && w.held++ < 80) return;
                    w.held = 0; w.said = ""; w.asked = true;
                    if (s.verb === "restore") lib.restore(w.ids(s.names)); else lib.purge(w.ids(s.names));
                    return;
                }
                if (w.said === "" && w.held++ < 120) return;
                if (w.held < 200) { w.held = 200; return; }        // one more round: the notice is laid out
                var p = note.mapToItem(stage, 0, 0);
                console.log("SAY\u001f" + JSON.stringify({ tag: s.tag, said: w.said, box: [p.x, p.y, note.width, note.height], in: [stage.width, stage.height] }));
                if (s.shot.length) stage.grabToImage(function (r) { r.saveToFile(s.shot); });
                w.held = 0; w.asked = false; w.at++;
            }
        }
    }
}
"""
STEPS = [("drive", "restore", ["drive.png"]), ("locked", "restore", ["locked.png"]), ("gone", "restore", ["never.png"]), ("gone for good", "purge", ["never.png"]),
         ("none of three", "restore", ["drive.png", "drive2.png", "locked.png"]), ("one of four", "restore", ["fine.png", "drive.png", "drive2.png", "locked.png"]),
         ("deleted one of two", "purge", ["spare.png", "never.png"]), ("fine", "restore", ["last.png"])]

tree, home, run = RUN / "tree", RUN / "home", RUN / "run"
try:
    for d in (tree, home, run):
        d.mkdir()
    run.chmod(0o700)
    subprocess.run("tar --exclude=.git --exclude=.claude --exclude='*.bak*' --exclude=__pycache__ -cf - . | (cd %s && tar -xf -)" % tree, shell=True, cwd=QS, check=True)
    trash = home / ".local/share/Trash"
    for d in (trash / "files", trash / "info", home / ".config/nyxus", home / ".cache", home / "Pictures", home / "media", home / "locked"):
        d.mkdir(parents=True, exist_ok=True)
    for d in (trash, trash / "files", trash / "info"):
        d.chmod(0o700)
    (home / ".config/nyxus/settings.json").write_text('{"schema_version":5,"look_set":"ice"}')
    for i, (n, where) in enumerate((("drive.png", "media/Stick/DCIM"), ("drive2.png", "media/Stick/DCIM"), ("locked.png", "locked"), ("fine.png", "Pictures"), ("spare.png", "Pictures"), ("last.png", "Pictures"))):
        (trash / "files" / n).write_bytes(png(20 + 30 * i))
        (trash / "info" / (n + ".trashinfo")).write_text("[Trash Info]\nPath=%s\nDeletionDate=2026-12-25T10:0%d:00\n" % (home / where / n, i))
    (home / "media").chmod(0o555); (home / "locked").chmod(0o555)
    shots = pathlib.Path(SHOTS or RUN / "shots"); shots.mkdir(parents=True, exist_ok=True)
    steps = [{"tag": t, "verb": v, "names": n, "shot": str(shots / (t.replace(" ", "-") + ".png"))} for t, v, n in STEPS]
    (tree / "qs-probe-t0229w.qml").write_text(PROBE.replace("STEPS", json.dumps(steps)))
    env = {"LANG": "C.UTF-8", "TZ": "UTC", "PATH": os.environ["PATH"], "HOME": str(home), "XDG_RUNTIME_DIR": str(run), "PYTHONDONTWRITEBYTECODE": "1", "XDG_DATA_HOME": str(home / ".local/share"),
           "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/t0229-bus", "WLR_BACKENDS": "headless", "WLR_LIBINPUT_NO_DEVICES": "1", "WLR_RENDERER": "pixman", "NYXUS_LOOK": "ice", "QT_QPA_PLATFORM": "wayland"}
    cage, qs = real("cage"), real("qs") or real("quickshell")
    if not cage or not qs:
        ok(False, "cage and qs are needed for this test")
    else:
        lock = pathlib.Path(os.environ.get("NYX_HEAVY_LOCK", pathlib.Path.home() / ".nyx-test" / "heavy.lock"))
        lock.parent.mkdir(parents=True, exist_ok=True)
        with open(lock, "a") as lk:
            fcntl.flock(lk, fcntl.LOCK_EX)
            p = subprocess.run(["timeout", "-k", "5", "120", cage, "--", qs, "-p", str(tree / "qs-probe-t0229w.qml")], env=env, capture_output=True, text=True)
        log = p.stdout + p.stderr
        said = {j["tag"]: j for j in (json.loads(x.split("\u001f", 1)[1]) for x in log.splitlines() if "SAY\u001f" in x)}
        ok("ENDED" in log, "the window ran to its end", "\n".join(log.splitlines()[-12:]))
        want = {"drive": "Not put back: the drive or folder it came from is not there", "locked": "Not put back: no permission to change its folder",
                "gone": "Not put back: it has changed or is gone from the Trash", "gone for good": "Not deleted: it has changed or is gone from the Trash",
                "none of three": "Nothing was put back. Left alone: 2 (drive or folder not there), 1 (no permission)",
                "one of four": "Put back 1. Left alone: 2 (drive or folder not there), 1 (no permission)",
                "deleted one of two": "Deleted 1 for good. Left alone: 1 (changed or gone)", "fine": "Put back"}
        for t, words in want.items():
            j = said.get(t, {"said": "", "box": [0, 0, 0, 0], "in": [0, 0]})
            ok(j["said"] == words, "%s: “%s”" % (t, words), j["said"])
            x, y, a, b = j["box"]
            ok(a > 0 and x >= 0 and y >= 0 and x + a <= j["in"][0] and y + b <= j["in"][1], "%s: the notice is inside a window 420 wide" % t, j["box"])
        ok(sorted(os.listdir(trash / "files")) == ["drive.png", "drive2.png", "locked.png"], "what was left alone is still in the bin", sorted(os.listdir(trash / "files")))
        noise = [x for x in log.splitlines() if ("TypeError" in x or "ReferenceError" in x or "Binding loop" in x) and "Photos" in x]
        ok(not noise, "no error from Photos' files", noise[:3])
finally:
    for d in (home / "media", home / "locked"):
        if d.is_dir():
            d.chmod(0o755)
    shutil.rmtree(RUN, ignore_errors=True)
print("test_t0229_bin_words: " + ("PASS" if not BAD else "FAIL %d" % len(BAD)))
sys.exit(1 if BAD else 0)
