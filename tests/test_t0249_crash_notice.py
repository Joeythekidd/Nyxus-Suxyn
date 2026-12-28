#!/usr/bin/env python3
"""T-0249 A: what the crash watcher (opt/nyxus/nyxus_crashd.py) puts on the screen.

An ordinary program's crash is an ordinary notice, which leaves by itself; only a crash of the desktop itself (Hyprland, the desktop
shell, the lock screen) waits for a click. A test copy under ~/.nyx-test never reaches the screen. The digest is written every time, a
program is told once a minute, a report can still be opened after ten minutes, and a sixth unread crash is not swallowed.

The real module, fed coredump records, with a stand-in notify-send first on PATH and an empty HOME. No bus, no journal, no window.
Run: python3 -B tests/test_t0249_crash_notice.py      (exit 0 = PASS;  T0249_CRASHD=/another/nyxus_crashd.py tests that file)
"""
import importlib.util, json, os, pathlib, sys, tempfile, time

sys.dont_write_bytecode = True
REPO = pathlib.Path(__file__).resolve().parent.parent
FILE = os.environ.get("T0249_CRASHD") or str(REPO / "opt/nyxus/nyxus_crashd.py")
bad = 0


def ok(cond, msg):
    global bad
    print(("PASS " if cond else "FAIL ") + msg)
    bad += not cond


def wait(f, secs=6):
    end = time.monotonic() + secs
    while time.monotonic() < end and not f():
        time.sleep(0.02)
    return f()


tmp = tempfile.TemporaryDirectory(prefix="t249a-")
H = tmp.name + "/home/someone"
os.makedirs(H)
os.makedirs(tmp.name + "/bin")
said = pathlib.Path(tmp.name) / "said"
# writes down what it was asked and then listens, as `notify-send --action` does; with "down" there it finds no notification server
pathlib.Path(tmp.name + "/bin/notify-send").write_text("""#!/usr/bin/python3
import json, os, sys, time
D = %r
open(D + "/said", "a").write(json.dumps([os.getpid(), sys.argv[1:]]) + "\\n")
if os.path.exists(D + "/down"): sys.exit(1)
time.sleep(60)
""" % tmp.name)
os.chmod(tmp.name + "/bin/notify-send", 0o755)
os.environ.update(HOME=H, PATH=tmp.name + "/bin:/usr/bin")
spec = importlib.util.spec_from_file_location("crashd", FILE)
m = importlib.util.module_from_spec(spec)
spec.loader.exec_module(m)
RUN = "/run/user/%d" % os.getuid()
SESSION = {"HOME": H, "XDG_RUNTIME_DIR": RUN}


def rec(comm, exe, cmdline, cwd=H, env=SESSION, **more):
    d = {"COREDUMP_COMM": comm, "COREDUMP_EXE": exe, "COREDUMP_CMDLINE": cmdline, "COREDUMP_CWD": cwd, "COREDUMP_PID": "4242",
         "COREDUMP_ENVIRON": "\n".join("%s=%s" % kv for kv in env.items())}
    d.update(more)
    return d


QS, LOG = "/usr/bin/quickshell", " --log-rules $'quickshell.io.fileview.debug=false'"
WL = dict(SESSION, WAYLAND_DISPLAY="wayland-1")
T = H + "/.nyx-test"

# ── who is quiet ──
quiet = {"a copy of the shell": rec("qs", QS, "qs -p " + T + "/x/shell.qml"),
         "started from there": rec("python3", "/usr/bin/python3.14", "/usr/bin/python3 -c 'import gi'", cwd=T + "/v0212/wt"),
         "its folder in bytes": rec("qs", QS, list(("qs -p " + T + "/x.qml").encode())),
         "only its home is there": rec("python3", "/usr/bin/python3.14", "/usr/bin/python3 -c 'import gi'", cwd="/var/tmp/x", env={"HOME": T + "/a/t1"})}
for what, r in quiet.items():
    ok(m._is_agent_test(r) is True, "quiet: a test copy under ~/.nyx-test (%s)" % what)
loud = {"an app": rec("easyeffects", "/usr/bin/easyeffects", "easyeffects --gapplication-service"),
        "the shell": rec("qs", QS, "qs" + LOG, env=WL), "a folder with a name like it": rec("app", "/usr/bin/app", "app", cwd=H + "/nyx-test")}
for what, r in loud.items():
    ok(m._is_agent_test(r) is False, "told: %s" % what)

# ── who is urgent ──
hurts = getattr(m, "_hurts_desktop", None)
urgent = {"Hyprland": rec("Hyprland", "/usr/bin/Hyprland", "Hyprland --watchdog-fd 4"),
          "the pinned Hyprland": rec("Hyprland", H + "/.local/opt/hyprland-0.56.2/bin/Hyprland", "Hyprland --watchdog-fd 4"),
          "the shell": rec("qs", QS, "qs" + LOG, env=WL), "the shell by its file": rec("qs", QS, "qs -p " + H + "/.config/quickshell/shell.qml", env=WL),
          "a thread of the shell": rec("QSGRenderThread", QS, "qs" + LOG, env=WL),
          "the shell after an update": rec("qs", QS + " (deleted)", "qs" + LOG, env=WL),
          "the lock screen": rec("qs", QS, "/usr/bin/qs -n -p /etc/xdg/quickshell/lock-shell.qml", env=WL)}
ordinary = {"an app": rec("easyeffects", "/usr/bin/easyeffects", "easyeffects"), "python": rec("python3", "/usr/bin/python3.14", "python3 /opt/nyxus/desktop/x.py"),
            "the password helper": rec("qs", QS, "qs -n -p " + H + "/.config/quickshell/scripts/../polkit-agent.qml", env=WL),
            "another quickshell": rec("qs", QS, "qs -p " + H + "/projects/bar/shell.qml", env=WL), "another config": rec("qs", QS, "qs -c other", env=WL),
            "a question to the shell": rec("qs", QS, "qs -p " + H + "/.config/quickshell/shell.qml ipc call lock state", env=WL),
            "a script called qs": rec("qs", "/usr/bin/bash", "/bin/bash " + H + "/bin/qs"),
            "a Hyprland in a window": rec("Hyprland", "/usr/bin/Hyprland", "Hyprland -c /tmp/try.conf", env=WL),
            "the shell in a box": rec("qs", QS, "qs", env={"HOME": "/tmp/h", "XDG_RUNTIME_DIR": "/tmp/run"}),
            "sound": rec("pipewire", "/usr/bin/pipewire", "/usr/bin/pipewire")}
if hurts is None:
    ok(False, "the watcher tells a crash of the desktop from another one")
else:
    for what, r in urgent.items():
        ok(hurts(r) is True, "urgent: %s" % what)
    for what, r in ordinary.items():
        ok(hurts(r) is False, "ordinary: %s" % what)


# ── what is sent, through the watcher's own main loop, with a journal made of these records ──
def sent():
    return [json.loads(line) for line in said.read_text().split("\n") if line] if said.exists() else []


def watch(records):
    """main() over a journalctl that prints these records and ends"""
    lines = "\n".join(json.dumps(dict(r, MESSAGE_ID=m.COREDUMP_MSG_ID)) for r in records)
    (pathlib.Path(tmp.name) / "journal").write_text(lines + "\n")
    j = pathlib.Path(tmp.name) / "bin/journalctl"
    j.write_text("#!/bin/sh\ncat %s/journal\nsleep 1\n" % tmp.name)
    j.chmod(0o755)
    before = len(sent())
    rc = m.main()
    time.sleep(0.4)
    return rc, sent()[before:]


digests = lambda: len(list(m.CRASH_DIR.glob("*.json")))      # noqa: E731
rc, got = watch([quiet["started from there"], ordinary["an app"], ordinary["an app"], urgent["the shell"]])
who = {a[-2]: next(x for x in a if x.startswith("--urgency")) for _pid, a in got}
ok(who == {"easyeffects crashed": "--urgency=normal", "qs crashed": "--urgency=critical"}, "the app's crash is an ordinary notice, the shell's an urgent one, the test copy's none (%s)" % who)
ok(len(got) == 2, "the same program twice in a minute is told once (%d notices)" % len(got))
ok(all("--action=default=View report" in a and "--action=view=View report" in a for _pid, a in got), "both open the report")
ok(digests() == 3, "every crash has its digest, the quiet one too (%d files: the two of one second share a name)" % digests())
rc, got = watch([ordinary["another quickshell"], urgent["the shell"]])
ok([next(x for x in a if x.startswith("--urgency")) for _pid, a in got] == ["--urgency=normal"], "another qs a moment later is an ordinary notice of its own (%d)" % len(got))

# ── the list: a notice is answered hours later, and many unread ones do not swallow a new one ──
ok(m.NOTIFY_WAIT_S >= 12 * 3600, "'View report' still works from the list hours later (%d s)" % m.NOTIFY_WAIT_S)
rc, got = watch([rec("app%d" % i, "/usr/bin/app%d" % i, "app%d" % i) for i in range(9)])
ok(len(got) == 9, "nine programs crash and nobody looks: each is told (%d)" % len(got))


def listening():
    n = 0
    for pid, _a in sent():
        try:
            n += open("/proc/%d/stat" % pid).read().rsplit(")", 1)[1].split()[0] != "Z"
        except OSError:
            pass
    return n


m.NOTIFY_SETTLE_S = 0
watch([rec("app9", "/usr/bin/app9", "app9")])
ok(wait(lambda: 0 < listening() <= 6), "and only a few of them go on listening (%d)" % listening())

# ── the shell has crashed: there is nobody to show the notice until it is back ──
m.NOTIFY_RETRY_S = (0.2, 0.2, 0.2, 0.2)
down = pathlib.Path(tmp.name) / "down"
down.touch()
m._LAST_NOTIFY.clear()
before = len(sent())
digest = m._record(urgent["the shell"])
try:
    m._notify("qs", "1", digest, True)
except TypeError:
    m._notify("qs", "1", digest)
wait(lambda: len(sent()) > before, 3)
down.unlink()
wait(lambda: len(sent()) > before + 1, 3)
ok(len(sent()) > before + 1, "the desktop was not up to show it: it is sent again (%d tries)" % (len(sent()) - before))

for pid, _a in sent():
    try:
        os.kill(pid, 9)
    except OSError:
        pass
print("\ntest_t0249_crash_notice: %s" % ("PASS" if not bad else "FAIL (%d)" % bad))
sys.stdout.flush()
time.sleep(0.2)
tmp.cleanup()
os._exit(1 if bad else 0)
