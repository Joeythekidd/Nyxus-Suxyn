#!/usr/bin/env python3
"""Q-002c: nvidia-smi is only asked when the card's runtime_status is `active` and never while NYXUS_AWAY=1.
SEALED PATH: PATH is a temp stub dir holding only a counting nvidia-smi; nothing else is reachable."""
import importlib.util, os, stat, sys, tempfile
from pathlib import Path

root = Path(__file__).resolve().parent.parent
if not Path("/proc/driver/nvidia").exists():
    print("SKIP: no /proc/driver/nvidia on this machine")
    sys.exit(0)
tmp = Path(tempfile.mkdtemp(prefix="gpugate-"))
log = tmp / "calls.log"
stub = tmp / "bin"; stub.mkdir()
smi = stub / "nvidia-smi"
smi.write_text('#!/bin/sh\necho "$@" >> "%s"\necho "7, 100, 6144, 40, 12.0, 60.0, 300, Stub GPU"\n' % log)
smi.chmod(smi.stat().st_mode | stat.S_IXUSR)
os.environ["PATH"] = str(stub)
status = tmp / "runtime_status"
os.environ["NYXUS_NV_STATUS_FILE"] = str(status)

spec = importlib.util.spec_from_file_location("sysmon_io", root / "sysmon-io.py")
m = importlib.util.module_from_spec(spec); spec.loader.exec_module(m)

def calls():
    return len(log.read_text().splitlines()) if log.exists() else 0

fails = 0
def check(name, cond):
    global fails
    print(("ok   " if cond else "FAIL ") + name)
    fails += 0 if cond else 1

for st in ("suspended", "suspending", "resuming", "error", "unsupported", ""):
    status.write_text(st + "\n"); os.environ.pop("NYXUS_AWAY", None)
    g = m._gpu(); p = m._gpuprocs()
    check("status %r: asleep, smi not called" % st, g.get("asleep") is True and p.get("asleep") is True and calls() == 0)
status.write_text("active\n")
os.environ["NYXUS_AWAY"] = "1"
g = m._gpu(); p = m._gpuprocs()
check("active + away: smi not called", g.get("asleep") is True and calls() == 0)
os.environ["NYXUS_AWAY"] = "0"
g = m._gpu()
check("active + here: smi called once and read", calls() == 1 and g.get("asleep") is False and g.get("utilPct") == 7.0)
sys.exit(1 if fails else 0)
