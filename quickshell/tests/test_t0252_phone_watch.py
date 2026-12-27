#!/usr/bin/env python3
"""T-0252: the Phone page's cable watch tells the truth in every state of its helper.

The watch helper (NYXUS_PHONE_USB) is a stand-in script, no real USB. Matrix: phone link
off and on, each with the helper missing, crash-looping and recovered; plus the two edges
Head asked for - a helper that prints watch-start and dies every time still ends in
"stopped" after its five tries, and Try again on a standing watch keeps the same process.
Every case is a shell of its own, started fresh. All of them read one copy of the tree, in which the waits between
the tries can be a tenth as long; a case is looked at a moment after the words it waits for are there, not after a fixed time.
Red on ship 930e5987, where the retry window and the dark counts do not exist.
"""
import fcntl, json, os, pathlib, shutil, subprocess, sys, tempfile

QS = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else pathlib.Path(__file__).resolve().parents[1]).resolve()
BASE = pathlib.Path(os.environ.get("NYX_TEST_TMP", pathlib.Path.home() / ".nyx-test" / "tmp"))
BASE.mkdir(parents=True, exist_ok=True)
RUN = pathlib.Path(tempfile.mkdtemp(prefix="t0252w-", dir=BASE))

PROBE_QML = """import Quickshell
import QtQuick
ShellRoot {
    FloatingWindow {
        id: w
        visible: true; implicitWidth: 1100; implicitHeight: 2600
        property var acts: ACTS              // [words to wait for, what to do then], one after the other; then the last look
        property int at: 0
        property int waited: 0
        property int since: -1
        Loader { id: ld; width: 1100; height: 2600 }
        function walk(it, out) {
            if (!it || it.visible === false) return;
            if (it.text !== undefined && String(it.text) !== "") out.push(String(it.text));
            for (var i = 0; i < it.children.length; ++i) walk(it.children[i], out);
        }
        Component.onCompleted: ld.setSource(Qt.resolvedUrl("SetPagePhone.qml"), {})
        Timer {
            interval: 200; running: true; repeat: true
            onTriggered: {
                w.waited += 200;
                if (ld.status === Loader.Error) { console.log("LOADFAIL"); Qt.quit(); return; }
                if (ld.status !== Loader.Ready) { if (w.waited > 20000) { console.log("NEVERREADY"); Qt.quit(); } return; }
                var out = []; w.walk(ld.item, out);
                const a = w.acts[w.at];
                if (w.since < 0 && (w.waited > 25000 || out.some(function (x) { return x.indexOf(a[0]) >= 0; }))) w.since = w.waited;
                if (w.since < 0 || w.waited < w.since + 1600) return;      // what must not be there has had the time to come
                if (a[1] === "retake") PhoneHub.retake();
                else if (a[1] === "link off") SettingsStore.setValue("phone_link_enabled", false);
                else { console.log("SHOWN\\u001f" + out.join("\\u001f")); Qt.quit(); return; }
                w.at++; w.waited = 0; w.since = -1;
            }
        }
    }
}
"""

# nyxus-phone answers the page's wireless read (the page calls it through `env PATH=…`, so env is the real one);
# everything else the page may call stays dead
DEAD = ("python3", "sh", "hyprctl")

KDE_EMPTY = ('#!/bin/bash\n'
             'if [ "$1" = status ]; then echo \'{"ok": true, "devices": [], "tools": {}, "installedPlugins": {}}\'; exit 0; fi\n'
             'exit 1\n')

# the wireless reader's other faces: nothing at all (with either exit code), words that are no answer, an answer without
# its fields, a failure in its own words, and one that has not answered yet
KDE_DEAD = "#!/bin/bash\nexit 1\n"
KDE_SILENT = "#!/bin/bash\nexit 0\n"
KDE_WORDS = "#!/bin/bash\necho 'Traceback (most recent call last)'\nexit 0\n"
KDE_BARE = "#!/bin/bash\necho '{}'\nexit 0\n"
KDE_NOLIST = "#!/bin/bash\necho '{\"ok\": true}'\nexit 0\n"
KDE_SAID = "#!/bin/bash\necho '{\"ok\": false, \"note\": \"KDE Connect is not running\"}'\nexit 0\n"
KDE_HANGS = "#!/bin/bash\nexec sleep 600\n"
STANDS = '#!/bin/bash\n[ "$1" = watch ] || exit 1\necho \'{"event":"watch-start"}\'\nexec sleep 600\n'

CRASH = "#!/bin/bash\nexit 1\n"
STARTDIE = '#!/bin/bash\necho \'{"event":"watch-start"}\'\nexit 1\n'
RECOVER = ('#!/bin/bash\n'
           'C=$HOME/.watchcount; n=$(cat "$C" 2>/dev/null || echo 0); echo $((n+1)) > "$C"\n'
           'if [ "$n" -lt 1 ]; then exit 1; fi\n'
           'echo \'{"event":"watch-start"}\'\n'
           'exec sleep 600\n')
PIDWATCH = ('#!/bin/bash\n'
            '[ "$1" = watch ] || exit 1\n'                    # the page also asks the helper for its status once: not a watch
            'echo $$ >> "$HOME/pids.txt"\n'
            'echo \'{"event":"watch-start"}\'\n'
            'exec sleep 600\n')

TREE = RUN / "tree"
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


def plant():
    TREE.mkdir()
    subprocess.run("tar --exclude=.git --exclude=.claude --exclude='*.bak*' -cf - . | (cd %s && tar -xf -)" % TREE,
                   shell=True, cwd=QS, check=True)
    hub = (TREE / "PhoneHub.qml").read_text(encoding="utf-8")
    ok(hub.count("watchBack.interval = 5000 * hub._restarts;") == 1, "the five tries wait 5, 10, 15, 20 and 25 seconds")
    (TREE / "PhoneHub.qml").write_text(hub.replace("watchBack.interval = 5000 * hub._restarts;", "watchBack.interval = Number(Quickshell.env(\"T0252_BACK\")) * hub._restarts;"), encoding="utf-8")

SEQ = [0]
def boot(tag, link_on, watch_stub, until, kde_stub=None, acts=(), back=5000):
    """until: the words the case waits for; acts: (what to do then, the words to wait for after it), one after the other;
    back: what the first wait between two tries is here, in ms (a case that needs the tries to end or to help takes 500)"""
    SEQ[0] += 1
    tag = "%02d-%s" % (SEQ[0], tag)
    tree, probe = TREE, "qs-probe-t0252w-%s.qml" % tag
    words = [until] + [w for _, w in acts]; todo = [a for a, _ in acts] + [""]
    (tree / probe).write_text(PROBE_QML.replace("ACTS", json.dumps(list(zip(words, todo)))))
    stubs = RUN / ("bin-" + tag); stubs.mkdir()
    for name in DEAD:
        (stubs / name).write_text("#!/bin/bash\nexit 1\n"); (stubs / name).chmod(0o755)
    (stubs / "nyxus-phone").write_text(kde_stub if kde_stub else "#!/bin/bash\nexit 1\n")
    (stubs / "nyxus-phone").chmod(0o755)
    if watch_stub is None:
        usb = str(stubs / "no-such-helper-anywhere")     # missing: exec fails, exit 127
    else:
        (stubs / "watch-stand-in").write_text(watch_stub); (stubs / "watch-stand-in").chmod(0o755)
        usb = str(stubs / "watch-stand-in")
    h = RUN / ("h-" + tag); r = RUN / ("x-" + tag)
    (h / ".config" / "nyxus").mkdir(parents=True); (h / ".local" / "share").mkdir(parents=True)
    (h / ".local" / "state" / "nyxus").mkdir(parents=True); (h / ".cache").mkdir()
    r.mkdir(); r.chmod(0o700)
    (h / ".config" / "nyxus" / "settings.json").write_text(json.dumps(
        {"schema_version": 5, "look_set": "ice", "phone_link_enabled": bool(link_on)}))
    env = {"LANG": "C.UTF-8", "QML_XHR_ALLOW_FILE_READ": "1", "PATH": str(stubs) + ":" + os.environ["PATH"],
           "HOME": str(h), "XDG_RUNTIME_DIR": str(r), "PYTHONDONTWRITEBYTECODE": "1",
           "DBUS_SYSTEM_BUS_ADDRESS": "unix:path=/nonexistent/t0252w-bus",
           "WLR_BACKENDS": "headless", "WLR_LIBINPUT_NO_DEVICES": "1", "WLR_RENDERER": "pixman",
           "NYXUS_LOOK": "ice", "QT_QPA_PLATFORM": "wayland", "NYXUS_BIN_DIR": str(stubs),
           "NYXUS_PHONE_USB": usb, "T0252_BACK": str(back)}
    qs = real("qs") or real("quickshell")
    lockp = pathlib.Path(os.environ.get("NYX_HEAVY_LOCK",
                str(pathlib.Path.home() / ".nyx-test" / "heavy.lock")))
    lockp.parent.mkdir(parents=True, exist_ok=True)
    with open(lockp, "w") as lk:
        fcntl.flock(lk, fcntl.LOCK_EX)
        p = subprocess.run(["timeout", "-k", "5", "80", real("cage") or "cage", "--", qs, "-p", str(tree / probe)],
                           env=env, capture_output=True, text=True)
    log = p.stdout + p.stderr
    rows = [l for l in log.splitlines() if "SHOWN\u001f" in l]
    return (rows[-1].split("\u001f")[1:] if rows else None), log, h

BAD = []
def ok(cond, what):
    print(("  ok   " if cond else "  FAIL ") + what)
    if not cond: BAD.append(what)

def main():
    plant()
    # ── link off ──────────────────────────────────────────────────────────
    t, log, _ = boot("off-missing", False, None, "Cable helper missing")
    ok(t is not None, "off+missing: the page loads")
    ok(bool(t) and any("Cable helper missing" in x for x in t), "off+missing: the missing helper is said")
    ok(bool(t) and any("The cable could not be watched" in x for x in t), "off+missing: the hero names the unwatched cable")
    ok(bool(t) and not any("No phone yet" in x for x in t), 'off+missing: no "No phone yet" about a cable nobody watched')
    ok(bool(t) and not any("Watching the cable" in x for x in t), 'off+missing: nothing claims "Watching the cable"')

    t, log, _ = boot("off-crash", False, CRASH, "Starting the cable watch again")
    ok(t is not None, "off+crash-loop: the page loads")
    ok(bool(t) and any("Starting the cable watch again" in x for x in t), "off+crash-loop: the retry window is named")
    ok(bool(t) and not any("Watching the cable" in x for x in t), 'off+crash-loop: nothing claims "Watching the cable"')
    ok(bool(t) and not any("Cable helper missing" in x for x in t), "off+crash-loop: a crash is not called missing")

    t, log, _ = boot("off-recover", False, RECOVER, "Watching the cable", back=500)
    ok(t is not None, "off+recovered: the page loads")
    ok(bool(t) and any("Watching the cable" in x for x in t), 'off+recovered: the chip returns to "Watching the cable"')
    ok(bool(t) and not any("Starting the cable watch again" in x for x in t), "off+recovered: the retry window is gone")
    ok(bool(t) and not any("watch stopped" in x for x in t), 'off+recovered: no "stopped" after a quiet recovery')

    # ── link on, the wireless list answers and is empty ──────────────────
    t, log, _ = boot("on-missing", True, None, "The cable could not be watched", kde_stub=KDE_EMPTY)
    ok(t is not None, "on+missing: the page loads")
    ok(bool(t) and any("The cable could not be watched" in x for x in t),
       "on+missing: the unwatched cable is said even with the wireless list read fine and empty")
    ok(bool(t) and not any("No phone yet" in x for x in t), 'on+missing: no "No phone yet" beside an unwatched cable')
    ok(bool(t) and not any("none here now" in x for x in t), 'on+missing: no "none here now" beside an unwatched cable')

    t, log, _ = boot("on-crash", True, CRASH, "Starting the cable watch again", kde_stub=KDE_EMPTY)
    ok(t is not None, "on+crash-loop: the page loads")
    ok(bool(t) and any("Starting the cable watch again" in x for x in t), "on+crash-loop: the retry window is named")
    ok(bool(t) and not any("could not be read" in x for x in t), "on+crash-loop: the good wireless read is not called failed")

    t, log, _ = boot("on-recover", True, RECOVER, "Watching the cable", kde_stub=KDE_EMPTY, back=500)
    ok(t is not None, "on+recovered: the page loads")
    ok(bool(t) and any("Watching the cable" in x for x in t), "on+recovered: the chip stands again")
    ok(bool(t) and any("No phone yet" in x for x in t),
       'on+recovered: the honest zero is back - watch standing, list read, truly no phone')

    # ── the watch stands, the wireless list was not read: no word of an empty network ──
    NONE = ("No phone yet", "none here now", "No phone in sight", "None seen", "no phone on this network")
    for tag, stub, said in (("dead", KDE_DEAD, "The phone helper did not answer."),
                            ("silent", KDE_SILENT, "The phone helper did not answer."),
                            ("words", KDE_WORDS, "Could not read KDE Connect."),
                            ("bare", KDE_BARE, "Could not read KDE Connect."),
                            ("nolist", KDE_NOLIST, "Could not read KDE Connect."),
                            ("said", KDE_SAID, "KDE Connect is not running")):
        t, log, _ = boot("read-" + tag, True, STANDS, "The phone list could not be read", kde_stub=stub)
        ok(t is not None, "list %s: the page loads" % tag)
        ok(bool(t) and "The phone list could not be read" in t, "list %s: the hero says the list could not be read" % tag)
        ok(bool(t) and said in t, "list %s: and why (%s)" % (tag, said))
        ok(bool(t) and not [x for x in t if any(n.lower() in x.lower() for n in NONE)], "list %s: nothing claims there is no phone %r" % (tag, [x for x in t or [] if any(n.lower() in x.lower() for n in NONE)]))

    t, log, _ = boot("read-hangs", True, STANDS, "Looking for phones", kde_stub=KDE_HANGS)
    ok(bool(t) and "Looking for phones" in t, "list still being read: the hero says it is looking")
    ok(bool(t) and not [x for x in t if any(n.lower() in x.lower() for n in NONE)], "list still being read: no word of an empty network yet %r" % [x for x in t or [] if any(n.lower() in x.lower() for n in NONE)])
    ok(bool(t) and "The phone list could not be read" not in t, "list still being read: not called failed either")

    # ── a failed read, then phone link switched off: the failure is not said of a link that is off ──
    t, log, _ = boot("read-dead-off", True, STANDS, "The phone list could not be read", kde_stub=KDE_DEAD,
                     acts=[("link off", "phone link is off")])
    ok(bool(t) and "phone link is off" in t, "failed, then switched off: the link reads off")
    ok(bool(t) and not any("could not be read" in x or "did not answer" in x for x in t), "failed, then switched off: no failed read is left standing")

    # ── a helper that prints watch-start and dies every time gives up as "stopped" ──
    t, log, _ = boot("startdie", False, STARTDIE, "The cable watch stopped", back=500)
    ok(t is not None, "start-then-die: the page loads")
    ok(bool(t) and any("The cable watch stopped" in x for x in t),
       'start-then-die: five tries, then "The cable watch stopped" - watch-start alone never resets the count')
    ok(bool(t) and not any("Starting the cable watch again" in x for x in t),
       "start-then-die: the retry window is over once the watch gave up")

    # ── Try again on a standing watch keeps the same process ─────────────
    t, log, h = boot("retake-pid", False, PIDWATCH, "Watching the cable",
                     acts=[("retake", "Watching the cable"), ("retake", "Watching the cable")])
    pids = (h / "pids.txt").read_text().split() if (h / "pids.txt").exists() else []
    ok(t is not None, "retake on a standing watch: the page loads")
    ok(len(pids) == 1, "retake on a standing watch keeps the same process (one pid ever: %r)" % pids)
    ok(bool(t) and any("Watching the cable" in x for x in t), "retake on a standing watch: still watching")

    print("test_t0252_phone_watch: " + ("PASS" if not BAD else "FAIL %d" % len(BAD)))
    shutil.rmtree(RUN, ignore_errors=True)
    return 1 if BAD else 0

if __name__ == "__main__":
    sys.exit(main())
