#!/usr/bin/env python3
"""T-0136 (PRP-0281): doctor and status see the clipboard watcher the session really starts.

The command lines are made from the shipped exec-once lines and bin/nyxus-clipboard itself; no process is looked at.
Run: python3 tests/test_t0136_clipboard_watch.py   (exit 0 = PASS)
"""
import importlib.machinery, importlib.util, os, pathlib, re, sys, tempfile

REPO = pathlib.Path(__file__).resolve().parent.parent
sys.dont_write_bytecode = True
bad = 0


def ok(cond, msg):
    global bad
    print(("PASS " if cond else "FAIL ") + msg)
    bad += 0 if cond else 1


def load(name, path):
    spec = importlib.util.spec_from_loader(name, importlib.machinery.SourceFileLoader(name, str(path)))
    mod = importlib.util.module_from_spec(spec)
    sys.modules[name] = mod
    spec.loader.exec_module(mod)
    return mod


wrapper = (REPO / "bin/nyxus-clipboard").read_text()
services = (REPO / "hypr/conf.d/nyxus-services.conf").read_text()
ok(re.search(r"^exec-once = .*exec nyxus-clipboard watch-text'", services, re.M) is not None, "the session starts the wrapper")
# what `ps` then shows: wl-paste with the wrapper's own path and `store`
real = {kind: 'wl-paste --type %s --watch /usr/local/bin/nyxus-clipboard store' % kind for kind in ("text", "image")}
ok(all('exec wl-paste --type %s --watch "$0" store' % kind in wrapper for kind in real), "the wrapper watches with its own store")
hand = {kind: "wl-paste --type %s --watch cliphist store" % kind for kind in ("text", "image")}

with tempfile.TemporaryDirectory() as tmp:
    os.environ["XDG_STATE_HOME"] = tmp
    doctor = load("t0136_doctor", REPO / "opt/nyxus/nyxus_doctor.py")
    status = load("t0136_status", REPO / "bin/nyxus-status")

    def verdict(cmds):
        doctor._PROCS = list(enumerate(cmds, 100))
        doctor.results.clear()
        doctor.check_cliphist()
        return doctor.results[-1]

    for how, cmds in (("started by the session", real), ("started by hand", hand)):
        r = verdict(cmds.values())
        ok(r["level"] == "ok" and "pid 100" in r["detail"], "doctor: both watchers %s are seen (%s)" % (how, r["detail"]))
    ok(verdict([real["text"]])["level"] == "warn", "doctor: one of the two is still a warning")
    ok(verdict(["cat cliphist store"])["level"] == "warn", "doctor: no watcher is still a warning")
    (pathlib.Path(tmp) / "nyxus").mkdir()
    (pathlib.Path(tmp) / "nyxus/clipboard-paused").touch()
    r = verdict([])
    ok(r["level"] == "ok" and "paused" in r["detail"], "doctor: paused on purpose is not a fault (%s)" % r["detail"])
    table = {k: rx for k, rx, _ in status.PROCESS_TABLE}
    for kind in ("text", "image"):
        ok(re.search(table["cliphist-%s" % kind], real[kind]) is not None and re.search(table["cliphist-%s" % kind], hand[kind]) is not None,
           "status: the %s watcher is seen, however it was started" % kind)

print("\ntest_t0136_clipboard_watch: %s" % ("PASS" if not bad else "FAIL (%d)" % bad))
sys.exit(1 if bad else 0)
