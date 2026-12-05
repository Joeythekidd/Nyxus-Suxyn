#!/usr/bin/env python3
"""Q-014: the privacy switches really gate their consumers. Runs against a throwaway HOME, never the real one.
   python3 tests/test_privacy_gates.py"""
import importlib.machinery, importlib.util, json, os, subprocess, sys, tempfile
from pathlib import Path

SRC = Path(__file__).resolve().parent.parent
home = Path(tempfile.mkdtemp(prefix="pv-home-"))
os.environ["HOME"] = str(home)
(home / ".config/nyxus").mkdir(parents=True)
sys.path.insert(0, "/usr/local/lib/nyxus"); sys.path.insert(0, str(SRC))
fails = []
def check(name, cond):
    print(("PASS " if cond else "FAIL ") + name)
    if not cond: fails.append(name)
def load(mod, fn):
    spec = importlib.util.spec_from_file_location(mod, SRC / fn); m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m); return m
def settings(d): (home / ".config/nyxus/settings.json").write_text(json.dumps(d))

# ---- weather: no network call at all unless allowed
w = load("weather_io", "weather-io.py")
calls = []
w._resolve_here = lambda: (calls.append(1) or (None, "stub", ""))
def run(conf, force=False):
    w._conf = lambda: dict(conf); calls.clear(); r = w.cmd_locate(force, False); return r, len(calls)
settings({"weather_auto_location": False})
check("switch off, undecided: no lookup", run({})[1] == 0)
check("switch off, here_on True: no lookup", run({"here_on": True})[1] == 0)
check("switch off, forced: still no lookup", run({}, True)[1] == 0)
settings({})
r, n = run({}); check("never set, never decided: no lookup (no silent first try)", n == 0 and r.get("undecided"))
check("never set, forced (the person pressed it): lookup", run({}, True)[1] == 1)
settings({"weather_auto_location": True})
check("switch on, undecided: one lookup", run({})[1] == 1)
check("switch on after an earlier off: lookup allowed again", run({"here_on": False})[1] == 1)
settings({})
check("old key here_on True keeps working", run({"here_on": True})[1] == 1)
check("old key here_on False: no lookup", run({"here_on": False})[1] == 0)
settings({"weather_auto_location": False})
check("state reports off", w._here_state({"here_on": True})["on"] is False)

# ---- crash flag
stub = home / "stub"; stub.mkdir()
(stub / "systemctl").write_text("#!/bin/sh\necho \"$@\" >> %s/systemctl.log\n" % home); (stub / "systemctl").chmod(0o755)
env = dict(os.environ, PATH="%s:/usr/bin:/bin" % stub)
flag = home / ".config/nyxus/crashd.disabled"
rio = [sys.executable, str(SRC / "recovery-io.py"), "crash-reports"]
st = lambda *a: json.loads(subprocess.run(rio + list(a), capture_output=True, text=True, env=env).stdout)
check("crash status on when no flag", st("status")["on"] is True)
check("crash off creates flag", st("off")["on"] is False and flag.exists())
check("crash status off", st("status")["on"] is False)
r = st("on"); check("crash on removes flag + starts unit (stubbed systemctl)", r["on"] is True and not flag.exists() and "--user start nyxus-crashd.service" in (home / "systemctl.log").read_text())

# ---- phone link gate
import shutil
PL = os.environ.get("PHONE_LINK") or shutil.which("nyxus-phone-link")
if not PL:
    print("SKIP phone-link checks: set PHONE_LINK=/path/to/nyxus-phone-link or put it on PATH")
else:
    spec = importlib.util.spec_from_loader("phone_link", importlib.machinery.SourceFileLoader("phone_link", PL))
    pl = importlib.util.module_from_spec(spec); spec.loader.exec_module(pl)
    started = []; pl.launch = lambda n: started.append(n); pl.running = lambda n: False
    settings({}); pl.main(["start"]); check("phone: key absent -> nothing started", not started)
    settings({"phone_link_enabled": False}); pl.main(["start"]); check("phone: off -> nothing started", not started)
    settings({"phone_link_enabled": True}); pl.main(["start"]); check("phone: on -> daemon + indicator started", started == ["kdeconnectd", "kdeconnect-indicator"])
# ---- D5: `here on --allow` works even though settings.json (saved ~0.3 s later) still says false
settings({"weather_auto_location": False})
w._conf = lambda: {"here_on": False}; calls.clear()
w._FORCE_ALLOW = False; check("race: stale alias false, no --allow -> no lookup", (w.cmd_locate(True, False), len(calls))[1] == 0)
w._FORCE_ALLOW = True; w.cmd_locate(True, False); check("race: --allow -> lookup attempted", len(calls) == 1)
w._FORCE_ALLOW = False

# ---- D1: nothing asks KDE Connect while Phone link is off (stub gdbus logs every call)
import stat
stubd = home / "stub2"; stubd.mkdir(); glog = home / "gdbus.log"
(stubd / "gdbus").write_text("#!/bin/sh\necho \"$@\" >> %s\nexit 1\n" % glog); (stubd / "gdbus").chmod(0o755)
penv = dict(os.environ, PATH="%s:/usr/bin:/bin" % stubd)
NP = os.environ.get("NYXUS_PHONE") or shutil.which("nyxus-phone")
if NP:
    settings({}); r = subprocess.run([sys.executable, NP, "status"], capture_output=True, text=True, env=penv)
    check("phone backend off: says Phone link is off, no gdbus call", "Phone link is off" in r.stdout and not glog.exists())
else:
    print("SKIP nyxus-phone checks: set NYXUS_PHONE=/path/to/nyxus-phone")
pio = load("photos_io", "photos-io.py")
pio._phone_tool = lambda: (_ for _ in ()).throw(AssertionError("asked the phone tool while off"))
outs = []; pio.out = lambda o: outs.append(o)
settings({}); pio.cmd_phones([]); pio.cmd_sendphone(["dev", "f"])
check("photos-io phones/sendphone off: no phone tool call", len(outs) == 2 and all(o.get("off") for o in outs))

# ---- D6/D7: installer writes nothing without its anchor; backs up an existing autostart file
INST = os.environ.get("PHONE_GATE_INSTALLER")
if INST:
    def inst(h, *a):
        return subprocess.run(["bash", INST, *a], capture_output=True, text=True, env=dict(os.environ, HOME=str(h)))
    h1 = home / "i1"; (h1 / ".config/hypr").mkdir(parents=True); (h1 / ".config/hypr/hyprland.conf").write_text("x\n")
    r = inst(h1); files = sorted(str(p.relative_to(h1)) for p in h1.rglob("*") if p.is_file())
    check("installer: anchor missing -> exit 1 and nothing written", r.returncode == 1 and files == [".config/hypr/hyprland.conf"])
    h2 = home / "i2"; (h2 / ".config/hypr").mkdir(parents=True); (h2 / ".config/autostart").mkdir(parents=True)
    (h2 / ".config/hypr/hyprland.conf").write_text("a\nexec-once = /usr/bin/kdeconnectd\nexec-once = kdeconnect-indicator\nb\n")
    au = h2 / ".config/autostart/org.kde.kdeconnect.daemon.desktop"; au.write_text("MINE\n")
    r = inst(h2); bak = list(au.parent.glob("*.bak-phonelink-*"))
    check("installer: existing autostart file backed up first", r.returncode == 0 and len(bak) == 1 and bak[0].read_text() == "MINE\n" and "Hidden=true" in au.read_text())
    r = inst(h2, "--undo")
    check("installer --undo: original lines + autostart file back, nothing deleted",
          "exec-once = /usr/bin/kdeconnectd" in (h2 / ".config/hypr/hyprland.conf").read_text() and au.read_text() == "MINE\n")
    # D9: an existing ~/.local/bin/nyxus-phone is backed up and comes back byte-identical after --undo
    h3 = home / "i3"; (h3 / ".config/hypr").mkdir(parents=True); (h3 / ".local/bin").mkdir(parents=True)
    (h3 / ".config/hypr/hyprland.conf").write_text("a\nexec-once = /usr/bin/kdeconnectd\nexec-once = kdeconnect-indicator\nb\n")
    ph = h3 / ".local/bin/nyxus-phone"; orig = bytes(range(256)) + b"#original\n"; ph.write_bytes(orig); ph.chmod(0o755)
    r = inst(h3); bk = list(ph.parent.glob("nyxus-phone.bak-phonelink-*"))
    check("installer: existing nyxus-phone backed up before overwrite", r.returncode == 0 and len(bk) == 1 and bk[0].read_bytes() == orig and ph.read_bytes() != orig)
    r = inst(h3, "--undo")
    check("installer --undo: nyxus-phone byte-identical to the original", r.returncode == 0 and ph.exists() and ph.read_bytes() == orig)
else:
    print("SKIP installer checks: set PHONE_GATE_INSTALLER=/path/to/install-phone-link-gate.sh")

print("RESULT", "FAIL %s" % fails if fails else "ALL PASS"); sys.exit(1 if fails else 0)
