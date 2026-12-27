#!/usr/bin/env python3
"""T-0244 group 4: the sixteen pages' new honest faces, judged by what is SHOWN.

Pages whose dead reader can be staged load for real in a headless cage with that reader
stubbed to fail: a dead firmware read must not open on "No Secure Boot here"; a dead
sharing check is not "not installed"; a dead font list is not "0 fonts"; localectl failing
is not "No system language is set"; a dead theme scan is not "no other themes installed";
a damaged sticky-desk.json is not "no notes out"; Reset and Date & time must show their new
drawn-over-time readings' honest words. The faces that need live state a cage cannot stage
(Keep awake held, a mid-run probe failure) are pinned as source shapes at the end.
All red on the group's base, ship 930e5987, where the dead readers wear empty-room faces.
"""
import fcntl, os, pathlib, shutil, subprocess, sys, tempfile

QS = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else pathlib.Path(__file__).resolve().parents[1]).resolve()
BASE = pathlib.Path(os.environ.get("NYX_TEST_TMP", pathlib.Path.home() / ".nyx-test" / "tmp"))
BASE.mkdir(parents=True, exist_ok=True)
RUN = pathlib.Path(tempfile.mkdtemp(prefix="t0244-", dir=BASE))
PROBE = "qs-probe-t0244.qml"

PROBE_QML = """import Quickshell
import QtQuick
ShellRoot {
    FloatingWindow {
        id: w
        visible: true; implicitWidth: 1100; implicitHeight: 2600
        property int ticks: 0
        Loader { id: ld; width: 1100; height: 2600 }
        function walk(it, out) {
            if (!it || it.visible === false) return;
            if (it.text !== undefined && String(it.text) !== "") out.push(String(it.text));
            for (var i = 0; i < it.children.length; ++i) walk(it.children[i], out);
        }
        // a reader of the page still at work: the last word is taken when all of them are done, not after a fixed time
        property int calm: 0
        function busy(it) {
            if (!it) return false;
            var r = it.resources || [], c = it.children || [], i;
            for (i = 0; i < r.length; ++i) if (r[i] && r[i].command !== undefined && r[i].running === true) return true;
            for (i = 0; i < c.length; ++i) if (w.busy(c[i])) return true;
            return false;
        }
        Timer {
            interval: 300; running: true; repeat: true
            onTriggered: {
                w.ticks++;
                if (w.ticks === 1) { ld.setSource(Qt.resolvedUrl("TARGET"), {}); return; }
                if (ld.status === Loader.Error) { console.log("LOADFAIL"); Qt.quit(); return; }
                if (ld.status !== Loader.Ready) { if (w.ticks > 200) { console.log("NEVERREADY"); Qt.quit(); } return; }
                var out = []; w.walk(ld.item, out);
                console.log("SHOWN\\u001f" + out.join("\\u001f"));
                w.calm = w.busy(ld.item) ? 0 : w.calm + 1;
                if (w.calm >= 5) Qt.quit();
            }
        }
    }
}
"""

# python3 kills every *-io.py reader; the rest are the group's own tools
FAILERS = ("python3", "nyxus-share-portal-status", "nyxus-fonts", "localectl",
           "nyxus-house", "nyxus-hwcaps", "nyxus-mono-audio", "gsettings")

def real(tool):
    """The program itself: under scripts/run-tests.sh the first `qs` and `cage` on PATH only print TRIPWIRE."""
    for d in os.environ.get("PATH", "/usr/bin").split(os.pathsep) + ["/usr/bin"]:
        p = os.path.join(d or ".", tool)
        try:
            if os.path.isfile(p) and os.access(p, os.X_OK) and b"TRIPWIRE" not in open(p, "rb").read(256):
                return p
        except OSError:
            pass
    return None


SEQ = [0]
def boot(target, extra_stubs=(), seed=None):
    # the sequence number keeps two boots of the same page apart (Datetime boots twice)
    SEQ[0] += 1
    tag = "%02d-%s" % (SEQ[0], (target[7:16].rstrip(".").lower() or "home"))
    tree = RUN / ("tree-" + tag); tree.mkdir()
    subprocess.run("tar --exclude=.git --exclude=.claude --exclude='*.bak*' -cf - . | (cd %s && tar -xf -)" % tree,
                   shell=True, cwd=QS, check=True)
    (tree / PROBE).write_text(PROBE_QML.replace("TARGET", target))
    stubs = RUN / ("bin-" + tag); stubs.mkdir()
    for name in FAILERS + tuple(extra_stubs):
        (stubs / name).write_text("#!/bin/sh\nexit 1\n"); (stubs / name).chmod(0o755)
    h = RUN / ("h-" + tag); r = RUN / ("x-" + tag)
    (h / ".config" / "nyxus").mkdir(parents=True); (h / ".local" / "share").mkdir(parents=True)
    (h / ".local" / "state" / "nyxus").mkdir(parents=True); (h / ".cache").mkdir()
    r.mkdir(); r.chmod(0o700)
    (h / ".config" / "nyxus" / "settings.json").write_text('{"schema_version":5,"look_set":"ice"}')
    if seed:
        for rel, text in seed.items():
            p = h / rel
            p.parent.mkdir(parents=True, exist_ok=True)
            p.write_text(text)
    env = {"LANG": "C.UTF-8", "QML_XHR_ALLOW_FILE_READ": "1", "PATH": str(stubs) + ":" + os.environ["PATH"],
           "HOME": str(h), "XDG_RUNTIME_DIR": str(r), "PYTHONDONTWRITEBYTECODE": "1",
           "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/t0244-bus",
           "WLR_BACKENDS": "headless", "WLR_LIBINPUT_NO_DEVICES": "1", "WLR_RENDERER": "pixman",
           "NYXUS_LOOK": "ice", "QT_QPA_PLATFORM": "wayland", "NYXUS_BIN_DIR": str(stubs)}
    qs, cage = real("qs") or real("quickshell"), real("cage")
    if not qs or not cage: return None, "qs and cage are needed: the page was not loaded"
    lockp = pathlib.Path(os.environ.get("NYX_HEAVY_LOCK",
                str(pathlib.Path.home() / ".nyx-test" / "heavy.lock")))
    lockp.parent.mkdir(parents=True, exist_ok=True)
    with open(lockp, "w") as lk:
        fcntl.flock(lk, fcntl.LOCK_EX)
        p = subprocess.run(["timeout", "-k", "5", "80", cage, "--", qs, "-p", str(tree / PROBE)],
                           env=env, capture_output=True, text=True)
    log = p.stdout + p.stderr
    rows = [l for l in log.splitlines() if "SHOWN\u001f" in l]
    return (rows[-1].split("\u001f")[1:] if rows else None), log

BAD = []
def ok(cond, what):
    print(("  ok   " if cond else "  FAIL ") + what)
    if not cond: BAD.append(what)

def main():
    # a stubbed sh kills this page's one probe: the firmware read
    t, log = boot("SetPageSecboot.qml", extra_stubs=("sh",))
    ok(t is not None, "Secure Boot loads and speaks with a dead firmware read")
    ok(bool(t) and any("Could not be checked" in x or "Firmware state could not be read" in x for x in t),
       "Secure Boot: the dead read is said")
    ok(bool(t) and not any("No Secure Boot here" in x for x in t),
       'Secure Boot: no "No Secure Boot here" about a machine nobody read')
    ok(bool(t) and not any("Legacy BIOS" in x for x in t),
       'Secure Boot: no "Legacy BIOS" fact from a default')

    t, log = boot("SetPageScreenshare.qml")
    ok(t is not None, "Screen sharing loads and speaks with a dead checker")
    ok(bool(t) and any("Could not be checked" in x for x in t), "Screen sharing: the dead check is said")
    ok(bool(t) and not any("is not installed" in x for x in t),
       'Screen sharing: no "is not installed" about parts nobody looked at')

    t, log = boot("SetPageFonts.qml")
    ok(t is not None, "Fonts loads and speaks with a dead list tool")
    # the long note is help text (SetCard shows notes only with Prefs.settingsHelp on);
    # the always-visible face is the Installed figure's dash with its "could not be read"
    ok(bool(t) and any("could not be read" in x for x in t), "Fonts: the dead list is said")
    ok(bool(t) and not any("No fonts were listed" in x for x in t),
       'Fonts: no "No fonts were listed" when the tool itself died')

    t, log = boot("SetPageLanguage.qml")
    ok(t is not None, "Language loads and speaks with localectl failing")
    ok(bool(t) and any("The system language could not be read" in x for x in t),
       "Language: localectl present-but-failing is said")
    ok(bool(t) and not any("No system language is set" in x for x in t),
       'Language: no "No system language is set" from a thrown-away error')

    t, log = boot("SetPageCursor.qml", extra_stubs=("sh",))
    ok(t is not None, "Mouse pointer loads and speaks with a dead theme scan")
    ok(bool(t) and any("could not be counted" in x or "could not be read" in x for x in t),
       "Mouse pointer: the dead scan is said")
    ok(bool(t) and not any("No pointer themes are installed" in x for x in t),
       'Mouse pointer: no "No pointer themes are installed" when the scan died')

    t, log = boot("SetPageWidgets.qml",
                  seed={".local/state/nyxus/sticky-desk.json": "{ this is not json"})
    ok(t is not None, "Widgets loads and speaks with a damaged notes file")
    ok(bool(t) and any("could not be read" in x for x in t), "Widgets: the damaged file is said")
    ok(bool(t) and not any(x.startswith("None. Drag a note") for x in t),
       'Widgets: a damaged file is not "None"')

    # the two pages with a new reading drawn over time: honest words on an empty record
    t, log = boot("SetPageReset.qml")
    ok(t is not None, "Reset loads")
    ok(bool(t) and any("What you changed" in x for x in t), "Reset: the change-history card exists")

    t, log = boot("SetPageDatetime.qml",
                  seed={".config/nyxus/clock.json": "{ this is not json"})
    ok(t is not None, "Date & time loads with a damaged clock.json")
    ok(bool(t) and any("The focus record could not be read" in x for x in t),
       "Date & time: a damaged focus record is said, not shown as never-focused")

    t, log = boot("SetPageDatetime.qml")
    ok(t is not None, "Date & time loads with no clock.json")
    ok(bool(t) and any("No focus blocks this fortnight" in x for x in t),
       "Date & time: no record at all is an honest never-focused zero")

    # ── the faces a cage cannot stage, pinned as source shapes ────────────────
    idle = (QS / "SetPageIdle.qml").read_text(encoding="utf-8")
    ok("Sys.keepAwake" in idle and "Held awake right now" in idle,
       "Keep awake: the hero reads the live hold (source shape)")
    hw = (QS / "SetPageHardware.qml").read_text(encoding="utf-8")
    ok("probeFailed" in hw and hw.count("The hardware probe failed") >= 6,
       "Hardware: all six capability rows have the probe-failed face (source shape)")
    acc = (QS / "SetPageAccess.qml").read_text(encoding="utf-8")
    ok("exit 3" in acc and "gsettings is not installed" in acc,
       "Accessibility: a missing gsettings no longer exits 0 (source shape)")
    ok("monoNote" in acc and "Mono audio was not applied" in acc,
       "Accessibility: mono audio failures speak (source shape)")
    mouse = (QS / "SetPageMouse.qml").read_text(encoding="utf-8")
    ok('page.probed && !page.listFailed ? String(page.mice.length) : "—"' in mouse,
       "Mouse: a failed list shows dashes, not zero counts (source shape)")
    sta = (QS / "SetPageStation.qml").read_text(encoding="utf-8")
    ok("exit 127" in sta and "Rooms.roomLabel" in sta,
       "Rooms: a missing tool exits 127, and the hero names the live room (source shape)")
    sc = (QS / "SetPageShortcuts.qml").read_text(encoding="utf-8")
    ok("ownUnread" in sc and "Your shortcuts could not be read" in sc,
       "Shortcuts: an unreadable own file has its own face (source shape)")
    nt = (QS / "SetPageNotes.qml").read_text(encoding="utf-8")
    ok("In the notebook" in nt and "newestNotes" in nt,
       "Notes: the notebook list fills the page (source shape)")
    ct = (QS / "SetPageControl.qml").read_text(encoding="utf-8")
    ok("Hottest sensor" in ct and "What it watches" in ct,
       "Hardware app page: the band is named and the page is filled (source shape)")

    print("test_t0244_pages4_shown: " + ("PASS" if not BAD else "FAIL %d" % len(BAD)))
    return 1 if BAD else 0

try:
    sys.exit(main())
finally:
    shutil.rmtree(RUN, ignore_errors=True)
