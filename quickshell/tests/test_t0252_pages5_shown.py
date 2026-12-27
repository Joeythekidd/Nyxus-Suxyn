#!/usr/bin/env python3
"""T-0252 group 5: About, Background, Phone, Security - honest faces judged by what is SHOWN.

Each page loads for real in a headless cage with its readers stubbed dead: About must say
the computer could not be read, never sit on "Reading this computer..." forever; the others'
rows arrive as the pages are built. Red on ship 930e5987, where the faces do not exist.
"""
import fcntl, json, os, pathlib, subprocess, sys, tempfile

QS = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else pathlib.Path(__file__).resolve().parents[1]).resolve()
BASE = pathlib.Path(os.environ.get("NYX_TEST_TMP", pathlib.Path.home() / ".nyx-test" / "tmp"))
BASE.mkdir(parents=True, exist_ok=True)
RUN = pathlib.Path(tempfile.mkdtemp(prefix="t0252-", dir=BASE))
PROBE = "qs-probe-t0252.qml"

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
            if (it.checked !== undefined && it.pending !== undefined) out.push("SWITCH");
            for (var i = 0; i < it.children.length; ++i) walk(it.children[i], out);
        }
        Timer {
            interval: 700; running: true; repeat: true
            onTriggered: {
                w.ticks++;
                if (w.ticks === 1) { ld.setSource(Qt.resolvedUrl("TARGET"), {}); return; }
                if (ld.status === Loader.Error) { console.log("LOADFAIL"); Qt.quit(); return; }
                if (ld.status !== Loader.Ready) { if (w.ticks > 20) { console.log("NEVERREADY"); Qt.quit(); } return; }
                var out = []; w.walk(ld.item, out);
                console.log("SHOWN\\u001f" + out.join("\\u001f"));
                if (w.ticks >= 28) Qt.quit();
            }
        }
    }
}
"""

# About reads through sh/hyprctl and the meter; Background through nyxus-wallpaper-ctl;
# Phone through nyxus-phone; Security through its own helpers (python3 covers the *-io.py readers)
FAILERS = ("python3", "sh", "hyprctl", "env", "nyxus-wallpaper-ctl", "nyxus-phone")

def real(tool):
    # the pattern of test_t0146_settings_stages: the runner puts TRIPWIRE stand-ins first in PATH for the tools a test must
    # not reach; the shell and the cage of the probe itself are meant to be real
    for d in os.environ.get("PATH", "/usr/bin").split(os.pathsep):
        p = os.path.join(d or ".", tool)
        try:
            if os.path.isfile(p) and os.access(p, os.X_OK) and b"TRIPWIRE" not in open(p, "rb").read(256):
                return p
        except OSError:
            pass
    return None

SEQ = [0]
def boot(target, extra_stubs=(), seed=None, says=None):
    SEQ[0] += 1
    tag = "%02d-%s" % (SEQ[0], (target[7:16].rstrip(".").lower() or "page"))
    tree = RUN / ("tree-" + tag); tree.mkdir()
    subprocess.run("tar --exclude=.git --exclude=.claude --exclude='*.bak*' -cf - . | (cd %s && tar -xf -)" % tree,
                   shell=True, cwd=QS, check=True)
    (tree / PROBE).write_text(PROBE_QML.replace("TARGET", target))
    stubs = RUN / ("bin-" + tag); stubs.mkdir()
    for name in FAILERS + tuple(extra_stubs):
        (stubs / name).write_text("#!/bin/bash\n" + (says or {}).get(name, "") + "exit 1\n"); (stubs / name).chmod(0o755)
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
           "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/t0252-bus",
           "WLR_BACKENDS": "headless", "WLR_LIBINPUT_NO_DEVICES": "1", "WLR_RENDERER": "pixman",
           "NYXUS_LOOK": "ice", "QT_QPA_PLATFORM": "wayland", "NYXUS_BIN_DIR": str(stubs)}
    qs = real("qs") or real("quickshell")
    lockp = pathlib.Path(os.environ.get("NYX_HEAVY_LOCK",
                str(pathlib.Path.home() / ".nyx-test" / "heavy.lock")))
    lockp.parent.mkdir(parents=True, exist_ok=True)
    with open(lockp, "w") as lk:
        fcntl.flock(lk, fcntl.LOCK_EX)
        p = subprocess.run(["timeout", "-k", "5", "80", real("cage") or "cage", "--", qs, "-p", str(tree / PROBE)],
                           env=env, capture_output=True, text=True)
    log = p.stdout + p.stderr
    rows = [l for l in log.splitlines() if "SHOWN\u001f" in l]
    return (rows[-1].split("\u001f")[1:] if rows else None), log

BAD = []
def ok(cond, what):
    print(("  ok   " if cond else "  FAIL ") + what)
    if not cond: BAD.append(what)

def main():
    t, log = boot("SetPageAbout.qml")
    ok(t is not None, "About loads and speaks with every reader dead")
    ok(bool(t) and any("could not be read" in x for x in t),
       "About: the dead read is said")
    ok(bool(t) and any("Try again" in x for x in t),
       "About: the dead read offers a way back")
    ok(bool(t) and not any("Reading this computer" in x for x in t),
       'About: no "Reading this computer..." running forever on a dead reader')


    t, log = boot("SetPageWallpaper.qml")
    ok(t is not None, "Background loads and speaks with a dead wallpaper helper")
    ok(bool(t) and any("could not be read" in x for x in t),
       "Background: the dead helper is said")
    ok(bool(t) and not any("No pictures found" in x for x in t),
       'Background: no "No pictures found" library nobody could list')
    ok(bool(t) and not any("No picture set" in x for x in t),
       'Background: no "No picture set" from a read that died')


    # the wireless link on, so the dead wireless read is part of the face being judged
    t, log = boot("SetPagePhone.qml", seed={
        ".config/nyxus/settings.json":
            '{"schema_version":5,"look_set":"ice","phone_link_enabled":true}'})
    ok(t is not None, "Phone loads and speaks with a dead phone helper")
    ok(bool(t) and any("did not answer" in x or "Could not read KDE Connect" in x for x in t),
       "Phone: the dead helper is said")
    ok(bool(t) and not any("No phone in sight" in x for x in t),
       'Phone: no "No phone in sight" when nobody could look')
    ok(bool(t) and not any("None seen" in x for x in t),
       'Phone: the hero does not say "None seen" from a failed read')
    ok(bool(t) and not any("No phone yet" in x for x in t),
       'Phone: the hero does not say "No phone yet" about a list nobody read (VER-0557 fault 5)')
    ok(bool(t) and not any("none here now" in x for x in t),
       'Phone: no "none here now" from a dead list')


    t, log = boot("SetPageSecurity.qml")
    ok(t is not None, "Security loads and speaks with a dead posture reader")
    ok(bool(t) and any("could not be read" in x or "Not read" in x for x in t),
       "Security: the dead reader is said")
    ok(bool(t) and any("Try again" in x for x in t),
       "Security: the dead read offers a way back")
    ok(bool(t) and not any(x == "Off" for x in t),
       'Security: no protection painted "Off" by a read that died')
    ok(bool(t) and not any("Protected" in x for x in t),
       'Security: nothing says "Protected" when nobody could look')
    ok(bool(t) and not any("No encrypted volumes" in x for x in t),
       'Security: the disk card does not answer from an empty read')
    ok(bool(t) and not any("No security chip found" in x for x in t),
       'Security: the TPM row does not answer from an empty read')
    ok(bool(t) and not any("Checking…" in x or "Checking..." in x for x in t),
       'Security: no "Checking..." for ever on a dead reader')

    # the scanner and the shield answer, the protection reader is still dead (the page starts every helper through `env`)
    layers = [{"id": i, "title": n, "status": st, "why": "", "evidence": "", "steps": []} for i, n, st in (
        ("firewall", "Front gate", "EXPOSED"), ("mac", "Mac", "HARDENED"), ("fde", "Fde", "HARDENED"), ("secureboot", "Boot", "HARDENED"),
        ("sysctl", "Kernel", "HARDENED"), ("ports", "Ports", "HARDENED"), ("ssh", "Remote door", "EXPOSED"), ("dns", "Dns", "HARDENED"),
        ("usb", "Plug guard", "WARN"), ("packages", "Packages", "HARDENED"), ("privacy", "Privacy layer", "HARDENED"), ("lock", "Lock", "HARDENED"))]
    shield = {"schema": 1, "score": 60, "grade": "D", "layers": layers}      # without its own count and headline
    scanner = {"scanner": True, "vault": {}, "definitions": {"present": True}, "last_scan": {}}
    t, log = boot("SetPageSecurity.qml", says={"env":
        "case \"$*\" in\n*'nyxus-shield status'*) printf '%%s' '%s'; exit 0;;\n*'nyxus-hemera status'*) printf '%%s' '%s'; exit 0;;\nesac\n"
        % (json.dumps(shield), json.dumps(scanner))})
    t = t or []
    after = lambda title: t[t.index(title) + 1:][:3] if title in t else []
    look = [x for x in t if x.startswith("Look at: ")]
    ok(len(look) > 0 and all("Front gate" in x and "Remote door" in x and "Plug guard" not in x for x in look),
       "Security: what is exposed is named, before a warning: %s" % look)
    ok("9 of 12 layers stand" in t and "Every layer of protection stands" not in t, "Security: the layers themselves are counted")
    for title in ("Encrypted DNS", "Address hiding", "Secure Boot", "Keep definitions up to date"):
        ok(any("Not read" in x or "could not be read" in x for x in after(title)), "Security: %s is said not to be read: %s" % (title, after(title)))
    ok("SWITCH" not in t, "Security: no switch stands on Off (or On) before somebody looked")
    ok(not any("no EFI variables" in x or x.startswith("Off ·") for x in t) and "Turn on" not in t,
       "Security: no firmware, no definitions and no \"Turn on\" out of an empty read")

    print("test_t0252_pages5_shown: " + ("PASS" if not BAD else "FAIL %d" % len(BAD)))
    sys.exit(1 if BAD else 0)

main()
