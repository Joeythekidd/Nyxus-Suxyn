#!/usr/bin/env python3
"""T-0229 r3 (VER-0531): the Phone page LOADS and SHOWS the honest faces with a failing helper.

The page is loaded for real (qs in a headless cage, the loadtest's rig), with nyxus-phone stubbed
to fail and the cable watch off. Red on a50abbd3 twice over: the page there has two onExited on one
Process and does not load at all; and the shown faces did not exist. What must be ON SCREEN:
"Off" with "the cable watch is not running", and "the phone list could not be read".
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
RUN = pathlib.Path(tempfile.mkdtemp(prefix="t0812-phone-", dir=BASE))
PROBE = "qs-probe-t0812.qml"

def main():
    tree = RUN / "tree"; tree.mkdir()
    subprocess.run("tar --exclude=.git --exclude=.claude --exclude='*.bak*' -cf - . | (cd %s && tar -xf -)" % tree,
                   shell=True, cwd=QS, check=True)
    (tree / PROBE).write_text("""// walks every VISIBLE text on the loaded page and logs it
import Quickshell
import QtQuick
ShellRoot {
    FloatingWindow {
        id: w
        visible: true; implicitWidth: 1100; implicitHeight: 2400
        property int ticks: 0
        Loader { id: ld; width: 1100; height: 2400 }
        function walk(it, out) {
            if (!it || it.visible === false) return;
            if (it.text !== undefined && String(it.text) !== "") out.push(String(it.text));
            for (var i = 0; i < it.children.length; ++i) walk(it.children[i], out);
        }
        Timer {
            interval: 700; running: true; repeat: true
            onTriggered: {
                w.ticks++;
                if (w.ticks === 1) { ld.setSource(Qt.resolvedUrl("SetPagePhone.qml"), {}); return; }
                if (ld.status === Loader.Error) { console.log("LOADFAIL"); Qt.quit(); return; }
                if (ld.status !== Loader.Ready) { if (w.ticks > 20) { console.log("NEVERREADY"); Qt.quit(); } return; }
                var out = []; w.walk(ld.item, out);
                console.log("SHOWN\\u001f" + out.join("\\u001f"));
                if (w.ticks >= 10) Qt.quit();
            }
        }
    }
}
""")
    stubs = RUN / "bin"; stubs.mkdir()
    (stubs / "nyxus-phone").write_text("#!/bin/sh\nexit 1\n"); (stubs / "nyxus-phone").chmod(0o755)
    h = RUN / "home"; r = RUN / "xdg"
    (h / ".config" / "nyxus").mkdir(parents=True); (h / ".local" / "share").mkdir(parents=True); (h / ".cache").mkdir()
    r.mkdir(); r.chmod(0o700)
    (h / ".config" / "nyxus" / "settings.json").write_text(
        '{"schema_version":5,"look_set":"ice","phone_link_enabled":true,"phone_hub":false}')
    env = {"LANG": "C.UTF-8", "QML_XHR_ALLOW_FILE_READ": "1", "PATH": os.environ["PATH"],
           "HOME": str(h), "XDG_RUNTIME_DIR": str(r), "PYTHONDONTWRITEBYTECODE": "1",
           "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/t0812-bus",
           "WLR_BACKENDS": "headless", "WLR_LIBINPUT_NO_DEVICES": "1", "WLR_RENDERER": "pixman",
           "NYXUS_LOOK": "ice", "QT_QPA_PLATFORM": "wayland", "NYXUS_BIN_DIR": str(stubs)}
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
        p = subprocess.run(["timeout", "-k", "5", "75", cage, "--", qs, "-p", str(tree / PROBE)],
                           env=env, capture_output=True, text=True)
    log = p.stdout + p.stderr
    shown = [l for l in log.splitlines() if "SHOWN\u001f" in l]
    texts = shown[-1].split("\u001f")[1:] if shown else []
    bad = []
    def ok(cond, what):
        print(("  ok   " if cond else "  FAIL ") + what)
        if not cond: bad.append(what)
    ok("LOADFAIL" not in log and "NEVERREADY" not in log and shown != [], "the page loads with the failing helper on PATH")
    ok(any(t == "Off" for t in texts), 'the When-plugged-in tile shows "Off" with the watch off')
    ok(any("the cable watch is not running" in t for t in texts), "and says the cable watch is not running")
    ok(any("the phone list could not be read" in t for t in texts), "a failed phone read is shown as not read")
    ok(not any(t == "Backs up" for t in texts), 'nothing on the page claims "Backs up"')
    print("test_t0812_phone_shown: " + ("PASS" if not bad else "FAIL %d" % len(bad)))
    return 1 if bad else 0

try:
    sys.exit(main())
finally:
    shutil.rmtree(RUN, ignore_errors=True)
